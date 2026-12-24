#!/usr/bin/env swift
import CryptoKit
import Foundation

struct Pin: Decodable, Equatable {
    let commit, inventory: String
}

struct Inventory: Decodable {
    struct File: Decodable {
        let bytes: Int
        let sha256: String
    }
    struct Component: Decodable {
        let format, normalization: Int
        let requires: [String]
    }
    let schema: Int
    let reader: String
    let components: [String: Component]
    let files: [String: File]
}

let manager = FileManager.default
let baseline = "a935532bfea1975746543f257aa0fcff232b95f8"
let historical = [
    "GermanVerificationTests/installedPilot", "GermanInterpretationTests/germanV4Compatibility",
    "MorphologyIntegrationTests/readProducerDistribution", "EquivalenceIntegrationTests/indexedProducerDistribution",
    "PluralCoverageTests/nominativePluralCoverage", "PluralCoverageTests/indexedCoverage",
]
let candidate = [
    "DistributionTests/optionalPacks", "DistributionTests/regionalAndGrammaticalEvidence",
    "DistributionTests/invalidInstallations",
    "GermanVerificationTests/competingQualifiedHeadPreventsUnsafeDisplay",
    "GermanVerificationTests/sameArticleDoesNotResolveNumber",
    "GermanVerificationTests/outsideGenderCannotSupplyAnArticleOrTranslation",
]

func require(_ condition: Bool, _ message: String) {
    if !condition {
        FileHandle.standardError.write(Data("Compatibility gate failed — \(message)\n".utf8))
        exit(1)
    }
}

func digest(_ data: Data) -> String {
    SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
}

@discardableResult
func run(_ args: [String], environment: [String: String] = [:], capture: Bool = false) throws -> String {
    let task = Process()
    task.executableURL = URL(filePath: "/usr/bin/env")
    task.arguments = args
    task.environment = ProcessInfo.processInfo.environment.filter {
        ![
            "GERMAN_V4_DIRECTORY", "MORPHOLOGY_DIRECTORY",
            "EQUIVALENTS_DIRECTORY", "VERIFICATION_DIRECTORY", "VERIFICATION_SHA256", "LEXICON_INSTALLATION",
            "LEXICON_EXTENSION",
        ].contains($0.key)
    }.merging(environment) { _, value in value }
    let pipe = Pipe()
    if capture { task.standardOutput = pipe }
    try task.run()
    let bytes = capture ? pipe.fileHandleForReading.readDataToEndOfFile() : Data()
    task.waitUntilExit()
    require(task.terminationStatus == 0, args.joined(separator: " "))
    return String(decoding: bytes, as: UTF8.self).trimmingCharacters(in: .newlines)
}

func exercise(_ names: [String], environment: [String: String]) throws {
    let log = manager.temporaryDirectory.appending(path: UUID().uuidString)
    defer { try? manager.removeItem(at: log) }
    try run(
        [
            "swift", "test", "-c", "release", "--no-parallel", "--filter", names.joined(separator: "|"),
            "--experimental-event-stream-output", log.path,
        ], environment: environment)
    let expected = Set(names.map { "GermanLexiconTests.\($0)()" })
    var passed = Set<String>()
    for line in try Data(contentsOf: log).split(separator: 10) {
        guard let item = try JSONSerialization.jsonObject(with: Data(line)) as? [String: Any],
            let event = item["payload"] as? [String: Any], let test = event["testID"] as? String
        else { continue }
        let name = test.split(separator: "/").prefix(2).joined(separator: "/")
        require(event["kind"] as? String != "testSkipped", "skipped \(name)")
        if event["kind"] as? String == "testEnded", expected.contains(name),
            let messages = event["messages"] as? [[String: Any]],
            messages.contains(where: { $0["symbol"] as? String == "pass" })
        {
            require(passed.insert(name).inserted, "duplicate \(name)")
        }
    }
    require(!passed.isEmpty && passed == expected, "missing results \(expected.subtracting(passed).sorted())")
    print("Executed \(passed.sorted())")
}

func validate(_ root: URL, inventory: URL, pin: String, frozen: Bool) throws {
    let bytes = try Data(contentsOf: inventory)
    require(digest(bytes) == pin, "wrong inventory pin")
    let record = try JSONDecoder().decode(Inventory.self, from: bytes)
    let reference = try JSONDecoder().decode(
        Inventory.self, from: Data(contentsOf: URL(filePath: "Evaluation/verification-v2.json")))
    require(
        record.schema == 1 && Set(record.files.keys) == Set(reference.files.keys)
            && Set(record.components.keys) == ["German", "Morphology", "Equivalents", "Verification"],
        "undeclared component or incomplete installation")
    for (name, component) in record.components {
        require(
            component.format == (name == "Verification" ? 2 : 1) && component.normalization == 3
                && component.requires == reference.components[name]?.requires, "unsupported \(name)")
    }
    let models = root.appending(path: "Models")
    for (path, binding) in record.files {
        let url = root.appending(path: path)
        let flags = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        require(
            flags.isRegularFile == true && flags.isSymbolicLink == false
                && url.resolvingSymlinksInPath().path == root.resolvingSymlinksInPath().appending(path: path).path, path
        )
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        require(data.count == binding.bytes && digest(data) == binding.sha256, "installation drift \(path)")
    }
    func check(_ path: String, _ key: String, _ target: String) throws {
        let json =
            try JSONSerialization.jsonObject(with: Data(contentsOf: root.appending(path: path))) as? [String: Any]
        require(json?[key] as? String == record.files[target]?.sha256, "stale \(path) \(key)")
    }
    for pack in ["German", "Equivalents", "Verification"] {
        try check("Models/\(pack)/manifest.json", "sourceLockSHA256", "DataSources/German/sources.lock.json")
    }
    for language in ["en", "pt"] {
        try check("Models/Morphology/\(language).json", "sourceLockSHA256", "DataSources/Morphology/sources.lock.json")
    }
    try check("Models/Verification/manifest.json", "nativeLockSHA256", "DataSources/Morphology/sources.lock.json")
    require(
        record.files["Models/Verification/native.lock.json"]?.sha256
            == record.files["DataSources/Morphology/sources.lock.json"]?.sha256, "native lock copy")
    var env = [
        "LEXICON_INSTALLATION": models.path,
        "VERIFICATION_SHA256": record.files["Models/Verification/manifest.json"]!.sha256,
    ]
    if frozen {
        env["GERMAN_V4_DIRECTORY"] = models.appending(path: "German").path
        env["MORPHOLOGY_DIRECTORY"] = models.appending(path: "Morphology").path
        env["EQUIVALENTS_DIRECTORY"] = models.appending(path: "Equivalents").path
        env["VERIFICATION_DIRECTORY"] = models.appending(path: "Verification").path
    }
    print("Inventory \(pin), producer-tested reader \(record.reader), verification \(env["VERIFICATION_SHA256"]!)")
    try exercise(candidate + (frozen ? historical : []), environment: env)
}

func installed(_ repository: String) throws {
    let pins = try JSONDecoder().decode(
        [String: Pin].self, from: Data(contentsOf: URL(filePath: "Evaluation/Distributions.json")))
    guard let oldest = pins["oldest"], oldest.commit == baseline, let current = pins["current"] else {
        require(false, "missing pin")
        return
    }
    for pin in current == oldest ? [oldest] : [oldest, current] {
        let frozen = pin.commit == baseline
        let root = manager.temporaryDirectory.appending(path: UUID().uuidString)
        try manager.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: root) }
        let archive = root.appending(path: "input.tar")
        require(pin.commit.wholeMatch(of: #/[a-f0-9]{40}/#) != nil, "invalid commit")
        try run(
            [
                "git", "-C", repository, "archive", "--output", archive.path, pin.commit, "Models",
                "DataSources/German/sources.lock.json", "DataSources/Morphology/sources.lock.json",
            ] + (frozen ? [] : ["Distribution.json"]))
        try run(["tar", "-xf", archive.path, "-C", root.path])
        print("Reader \(try run(["git","rev-parse","HEAD"],capture:true)) × distribution \(pin.commit)")
        try validate(
            root,
            inventory: frozen
                ? URL(filePath: "Evaluation/verification-v2.json") : root.appending(path: "Distribution.json"),
            pin: pin.inventory, frozen: frozen)
    }
}

func audit(_ base: String) throws -> Bool {
    let paths = try run(["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"], capture: true).split(
        separator: "\0")
    print("Impact \(base) to HEAD — \(paths)")
    try run(["shasum", "-a", "256", "-c", "Evaluation/workflows.sha256"])
    for file in ["ci-pr", "ci", "release"] {
        let workflow = try String(contentsOf: URL(filePath: ".github/workflows/\(file).yml"), encoding: .utf8)
        let trigger = ["ci-pr": "pull_request:", "ci": "- main", "release": "- published"][file]!
        for token in [
            trigger, "Scripts/Compatibility.swift audit", "Scripts/Compatibility.swift installed",
            "permission-contents: read",
            "repositories: lexicon-models", "persist-credentials: false", "fetch-depth: 0",
            file == "release" ? "github.event.release.tag_name" : "needs: [swift-format, test]",
        ] {
            require(workflow.contains(token), "\(file) missing \(token)")
        }
        require(!workflow.contains("continue-on-error") && !workflow.contains("paths-ignore:"), "bypassed \(file)")
    }
    let deep = paths.isEmpty || !paths.allSatisfy { ["README.md", "CHANGELOG.md"].contains(String($0)) }
    if !deep { print("Only README or changelog changed. No reader, fixtures or delivery changes.") }
    return deep
}

func main() throws {
    let args = Array(CommandLine.arguments.dropFirst())
    switch args.first {
    case "release" where args.count == 2:
        let head = try run(["git", "rev-parse", "HEAD"], capture: true)
        _ = try audit("HEAD")
        require(try run(["git", "status", "--porcelain"], capture: true).isEmpty, "dirty release tree")
        try run(["swift", "test"])
        try installed(args[1])
        require(try run(["git", "status", "--porcelain"], capture: true).isEmpty, "changed release tree")
        require(try run(["git", "rev-parse", "HEAD"], capture: true) == head, "changed release head")
        print("Release preflight passed at \(head)")
    case "installed" where args.count == 2: try installed(args[1])
    case "candidate" where args.count == 3:
        let root = URL(filePath: args[1])
        try validate(root, inventory: root.appending(path: "Distribution.json"), pin: args[2], frozen: false)
    case "extension" where args.count == 2:
        try exercise(["ProducerExtensionTests/addedThenWithdrawn"], environment: ["LEXICON_EXTENSION": args[1]])
    case "audit" where args.count == 2:
        let deep = try audit(args[1])
        print("deep=\(deep)")
    default: require(false, "expected installed GIT_DIR, candidate ROOT SHA256, extension FIXTURES or audit BASE")
    }
}
do { try main() } catch {
    print(error)
    exit(1)
}
