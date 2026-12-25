# An unpacked export, so git grep is no shortcut.
mkdir -p ../v1.4-source
git archive HEAD game | tar -x -C ../v1.4-source
