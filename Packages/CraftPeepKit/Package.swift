// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CraftPeepKit",
    platforms: [.macOS(.v15), .iOS(.v18)],
    products: [
        .library(
            name: "CraftPeepKit",
            targets: [
                "Domain", "Persistence", "Ingestion", "Intelligence", "AI", "WidgetBuilder",
                "WidgetSpec", "WidgetExpr", "WidgetRuntime", "WidgetRender", "Images", "DesktopLayout"
            ]
        )
    ],
    dependencies: [
        // Third-party dependencies are pinned exactly; review before bumping.
        // SQLite (ADR-002).
        .package(url: "https://github.com/groue/GRDB.swift.git", exact: "7.12.0"),
        // HTML5 parsing for page sources only, inside Ingestion (ADR-015).
        .package(url: "https://github.com/scinfu/SwiftSoup.git", exact: "2.14.5")
    ],
    targets: [
        .target(name: "Domain"),
        .target(
            name: "Persistence",
            dependencies: ["Domain", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .target(
            name: "Ingestion",
            dependencies: ["Domain", .product(name: "SwiftSoup", package: "SwiftSoup")],
            resources: [.process("Resources")]
        ),
        .target(
            name: "Intelligence",
            dependencies: ["Domain"],
            resources: [.process("Resources")]
        ),
        .target(name: "AI", dependencies: ["Domain"]),
        .target(name: "Images", dependencies: ["Ingestion"]),
        .target(name: "WidgetSpec"),
        .target(name: "WidgetExpr"),
        .target(
            name: "WidgetRuntime",
            dependencies: ["WidgetSpec", "WidgetExpr", "Domain"],
            resources: [.process("Resources")]
        ),
        .target(name: "WidgetRender", dependencies: ["WidgetSpec", "WidgetExpr"]),
        .target(name: "WidgetBuilder", dependencies: ["AI", "WidgetSpec", "Domain", "Ingestion"]),
        .target(name: "DesktopLayout", dependencies: ["Domain", "WidgetSpec"]),
        .testTarget(name: "DesktopLayoutTests", dependencies: ["DesktopLayout", "Domain", "WidgetSpec", "WidgetRuntime"]),
        .testTarget(name: "WidgetExprTests", dependencies: ["WidgetExpr"]),
        .testTarget(name: "WidgetSpecTests", dependencies: ["WidgetSpec"]),
        .testTarget(
            name: "IngestionTests",
            dependencies: ["Ingestion", "Persistence", "Domain", .product(name: "GRDB", package: "GRDB.swift")],
            resources: [.copy("Fixtures")]
        ),
        .testTarget(name: "PersistenceTests", dependencies: ["Persistence", "Domain", .product(name: "GRDB", package: "GRDB.swift")]),
        .testTarget(name: "ImagesTests", dependencies: ["Images", "Ingestion", "Domain"]),
        .testTarget(
            name: "WidgetRuntimeTests",
            dependencies: ["WidgetRuntime", "WidgetRender", "WidgetSpec", "WidgetExpr", "Intelligence", "Persistence", "Domain"]
        ),
        .testTarget(
            name: "AITests",
            dependencies: ["AI", "WidgetBuilder", "WidgetRuntime", "WidgetSpec", "Intelligence", "Persistence", "Domain", "Ingestion", .product(name: "GRDB", package: "GRDB.swift")]
        ),
        .testTarget(
            name: "IntelligenceTests",
            dependencies: ["Intelligence", "Ingestion", "Persistence", "Domain"],
            resources: [.copy("Fixtures")]
        )
    ]
)
