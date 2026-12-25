import SwiftUI
import VisionKit

struct PairingScannerSheet: View {
    let onPaired: (PairingPayload) -> Void
    let onCancel: () -> Void

    var body: some View {
        ZStack(alignment: .topTrailing) {
            if DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                PairingScanner(onPaired: onPaired)
                    .ignoresSafeArea()
                Text("Point the camera at the QR code on your computer")
                    .font(Gr.title(16, heavy: false))
                    .padding(12)
                    .background(.black.opacity(0.6), in: Capsule())
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 24)
            } else {
                VStack(spacing: 12) {
                    Text("Camera unavailable")
                        .font(Gr.display(20))
                    Text("Allow camera access in Settings → Roadster Racing Controller, or scan the code with the Camera app.")
                        .font(Gr.title(15, heavy: false))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(.secondary)
                }
                .padding(40)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            Button("Cancel", action: onCancel)
                .font(Gr.display(14))
                .buttonStyle(.borderedProminent)
                .tint(.gray)
                .padding(20)
        }
        .background(Color.black)
    }
}

struct PairingScanner: UIViewControllerRepresentable {
    let onPaired: (PairingPayload) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onPaired: onPaired)
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])],
            qualityLevel: .fast,
            recognizesMultipleItems: false,
            isHighFrameRateTrackingEnabled: false,
            isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        if !scanner.isScanning {
            try? scanner.startScanning()
        }
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        private let onPaired: (PairingPayload) -> Void
        private var done = false

        init(onPaired: @escaping (PairingPayload) -> Void) {
            self.onPaired = onPaired
        }

        func dataScanner(_ dataScanner: DataScannerViewController, didAdd addedItems: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in addedItems {
                if case .barcode(let code) = item,
                   let text = code.payloadStringValue,
                   let payload = PairingPayload(string: text) {
                    done = true
                    dataScanner.stopScanning()
                    onPaired(payload)
                    return
                }
            }
        }
    }
}
