// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sbobina",
    platforms: [.macOS(.v15)],
    targets: [
        // whisper.cpp già compilato (con accelerazione Metal), per trascrivere sul Mac.
        // Versione b5454, la stessa del rilascio v1.9.5.
        .binaryTarget(
            name: "whisper",
            url: "https://github.com/ggml-org/whisper.cpp/releases/download/b5454/whisper-b5454-xcframework.zip",
            checksum: "e57f8c48933000acabc13bb913fbe82805d483a2deff692cc6738836bd92393b"
        ),
        // Tutta la logica e le viste: Deepgram, Whisper, coda, salvataggio, interfaccia.
        .target(name: "SbobinaKit", dependencies: ["whisper"]),
        // L'app vera: icona nella barra dei menu e popover.
        .executableTarget(name: "Sbobina", dependencies: ["SbobinaKit"]),
        // Strumento di sviluppo che genera le immagini del README dalle viste reali.
        .executableTarget(name: "Snapshots", dependencies: ["SbobinaKit"]),
        .testTarget(name: "SbobinaKitTests", dependencies: ["SbobinaKit"]),
    ]
)
