// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Sbobina",
    platforms: [.macOS(.v15)],
    targets: [
        // Tutta la logica e le viste: client Deepgram, coda, salvataggio, interfaccia.
        .target(name: "SbobinaKit"),
        // L'app vera: icona nella barra dei menu e popover.
        .executableTarget(name: "Sbobina", dependencies: ["SbobinaKit"]),
        // Strumento di sviluppo che genera le immagini del README dalle viste reali.
        .executableTarget(name: "Snapshots", dependencies: ["SbobinaKit"]),
        .testTarget(name: "SbobinaKitTests", dependencies: ["SbobinaKit"]),
    ]
)
