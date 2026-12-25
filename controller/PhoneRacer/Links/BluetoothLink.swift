import CoreBluetooth
import Foundation

final class BluetoothLink: StreamLink, @unchecked Sendable {
    private lazy var radio = BluetoothRadio(link: self)

    init(identity: HostIdentity, queue: DispatchQueue) {
        super.init(kind: .ble, identity: identity, queue: queue)
    }

    override func open() {
        queue.async { self.radio.start() }
    }

    override func close() {
        queue.async { self.radio.stop() }
    }
}

private final class BluetoothRadio: NSObject, CBPeripheralManagerDelegate {
    private weak var link: BluetoothLink?
    private let queue: DispatchQueue
    private var manager: CBPeripheralManager?
    private var psm: CBL2CAPPSM?
    private var pipes: [BluetoothPipe] = []

    init(link: BluetoothLink) {
        self.link = link
        queue = link.queue
    }

    func start() {
        guard manager == nil, ![.denied, .restricted].contains(CBPeripheralManager.authorization) else { return }
        manager = CBPeripheralManager(delegate: self, queue: queue, options: [CBPeripheralManagerOptionShowPowerAlertKey: false])
    }

    func stop() {
        pipes.forEach { $0.session.close() }
        manager?.stopAdvertising()
        if let psm { manager?.unpublishL2CAPChannel(psm) }
        manager?.delegate = nil
        manager = nil
        psm = nil
    }

    func peripheralManagerDidUpdateState(_ peripheral: CBPeripheralManager) {
        if peripheral.state == .poweredOn {
            if psm == nil { peripheral.publishL2CAPChannel(withEncryption: false) }
        } else {
            psm = nil
            pipes.forEach { $0.session.close() }
        }
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didPublishL2CAPChannel PSM: CBL2CAPPSM, error: Error?) {
        guard error == nil else { return }
        psm = PSM
        advertise()
    }

    func peripheralManager(_ peripheral: CBPeripheralManager, didOpen channel: CBL2CAPChannel?, error: Error?) {
        guard let channel, let link, error == nil, pipes.count < 4 else { return }
        if let central = channel.peer as? CBCentral {
            peripheral.setDesiredConnectionLatency(.low, for: central)
        }
        pipes.append(BluetoothPipe(channel, link: link, onOpen: { [weak self] in
            self?.queue.async { self?.manager?.stopAdvertising() }
        }, onClosed: { [weak self] pipe in
            self?.queue.async {
                self?.pipes.removeAll { $0 === pipe }
                self?.advertise()
            }
        }))
    }

    private func advertise() {
        guard let link, let manager, manager.state == .poweredOn, !manager.isAdvertising, let psm, link.session == nil else { return }
        let service = CBUUID(data: Data(LinkWire.bluetoothService(id: link.identity.id, psm: psm)))
        manager.startAdvertising([CBAdvertisementDataServiceUUIDsKey: [service]])
    }
}

private final class BluetoothPipe: NSObject, StreamDelegate, @unchecked Sendable {
    private(set) var session: StreamSession!
    private let channel: CBL2CAPChannel
    private let loop = RunLoopThread.shared
    private var unwritten = Data()
    private var finished = false

    init(_ channel: CBL2CAPChannel, link: BluetoothLink, onOpen: @escaping () -> Void, onClosed: @escaping (BluetoothPipe) -> Void) {
        self.channel = channel
        super.init()
        session = StreamSession(kind: .ble, identity: link.identity, speaksFirst: false, window: 6, clock: PhoneLink.nowMicros) { [weak self] data in
            self?.loop.perform { self?.write(data) }
        }
        session.onOpen = { [weak self, weak link] in
            guard let self, let link else { return }
            link.adopt(self.session)
            onOpen()
        }
        session.onPacket = { [weak link] in link?.onPacket?($0) }
        session.onClose = { [weak link] in
            link?.drop(self.session)
            self.loop.perform { self.finish() }
            onClosed(self)
        }
        loop.perform { self.begin() }
        link.queue.asyncAfter(deadline: .now() + 4) { [weak self] in
            guard let self, !self.session.isOpen else { return }
            self.session.close()
        }
    }

    private func begin() {
        for stream in [channel.inputStream, channel.outputStream] as [Stream?] {
            stream?.delegate = self
            stream?.schedule(in: .current, forMode: .default)
            stream?.open()
        }
        session.start()
    }

    private func finish() {
        guard !finished else { return }
        finished = true
        for stream in [channel.inputStream, channel.outputStream] as [Stream?] {
            stream?.delegate = nil
            stream?.close()
            stream?.remove(from: .current, forMode: .default)
        }
        session.onClose = nil
    }

    func stream(_ stream: Stream, handle event: Stream.Event) {
        switch event {
        case .hasBytesAvailable:
            read()
        case .hasSpaceAvailable:
            flush()
        case .endEncountered, .errorOccurred:
            session.close()
        default:
            break
        }
    }

    private func read() {
        guard let input = channel.inputStream else { return }
        var bytes = [UInt8](repeating: 0, count: 4096)
        while input.hasBytesAvailable {
            let count = input.read(&bytes, maxLength: bytes.count)
            guard count > 0 else { break }
            session.received(Data(bytes[0..<count]))
        }
    }

    private func write(_ data: Data) {
        guard !finished else { return }
        unwritten.append(data)
        flush()
    }

    private func flush() {
        guard !unwritten.isEmpty, let output = channel.outputStream else { return }
        while !unwritten.isEmpty, output.hasSpaceAvailable {
            let count = unwritten.withUnsafeBytes { output.write($0.bindMemory(to: UInt8.self).baseAddress!, maxLength: $0.count) }
            guard count > 0 else { return }
            unwritten = Data(unwritten.dropFirst(count))
        }
        if unwritten.isEmpty { session.wrote() }
    }
}

private final class RunLoopThread: Thread, @unchecked Sendable {
    static let shared: RunLoopThread = {
        let thread = RunLoopThread()
        thread.name = "controller.bluetooth"
        thread.qualityOfService = .userInteractive
        thread.start()
        thread.ready.wait()
        return thread
    }()

    private let ready = DispatchSemaphore(value: 0)
    private var loop: CFRunLoop!

    override func main() {
        loop = CFRunLoopGetCurrent()
        RunLoop.current.add(NSMachPort(), forMode: .default)
        ready.signal()
        while true { RunLoop.current.run(mode: .default, before: .distantFuture) }
    }

    func perform(_ block: @escaping () -> Void) {
        CFRunLoopPerformBlock(loop, CFRunLoopMode.defaultMode.rawValue, block)
        CFRunLoopWakeUp(loop)
    }
}
