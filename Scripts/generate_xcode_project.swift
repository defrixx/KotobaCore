import Foundation

struct PBX {
    private var counter = 1
    private var ids: [String: String] = [:]

    mutating func id(_ key: String) -> String {
        if let existing = ids[key] { return existing }
        let suffix = String(counter, radix: 16, uppercase: true)
        counter += 1
        let value = "A1B2C3D4E5F6" + String(repeating: "0", count: max(0, 12 - suffix.count)) + suffix
        ids[key] = value
        return value
    }
}

let root = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
let projectDir = root.appendingPathComponent("KotobaCore.xcodeproj", isDirectory: true)
try? FileManager.default.removeItem(at: projectDir)
try FileManager.default.createDirectory(at: projectDir, withIntermediateDirectories: true)

func relativeFiles(under path: String, suffix: String? = nil) -> [String] {
    let base = root.appendingPathComponent(path, isDirectory: true)
    guard let enumerator = FileManager.default.enumerator(at: base, includingPropertiesForKeys: [.isRegularFileKey]) else {
        return []
    }
    return enumerator.compactMap { item -> String? in
        guard let url = item as? URL else { return nil }
        let values = try? url.resourceValues(forKeys: [.isRegularFileKey])
        guard values?.isRegularFile == true else { return nil }
        if let suffix, !url.path.hasSuffix(suffix) { return nil }
        return String(url.path.dropFirst(root.path.count + 1))
    }.sorted()
}

let coreSources = relativeFiles(under: "Sources/KotobaCoreCore", suffix: ".swift")
let appSources = relativeFiles(under: "Sources/KotobaCoreApp", suffix: ".swift")
let resources = relativeFiles(under: "Sources/KotobaCoreApp/Resources").filter { !$0.hasSuffix(".DS_Store") }
let assetCatalogs = ["Packaging/Assets.xcassets"].filter {
    var isDirectory: ObjCBool = false
    return FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path, isDirectory: &isDirectory) && isDirectory.boolValue
}
let packaging = ["Packaging/Info.plist", "Packaging/Info-iOS.plist", "Packaging/AppIcon.icns"].filter {
    FileManager.default.fileExists(atPath: root.appendingPathComponent($0).path)
}

var pbx = PBX()
let projectID = pbx.id("project")
let mainGroupID = pbx.id("group.main")
let sourcesGroupID = pbx.id("group.sources")
let resourcesGroupID = pbx.id("group.resources")
let packagingGroupID = pbx.id("group.packaging")
let productsGroupID = pbx.id("group.products")
let appTargetID = pbx.id("target.app")
let coreTargetID = pbx.id("target.core")
let appProductID = pbx.id("product.app")
let coreProductID = pbx.id("product.core")
let appSourcesPhaseID = pbx.id("phase.app.sources")
let appResourcesPhaseID = pbx.id("phase.app.resources")
let appFrameworksPhaseID = pbx.id("phase.app.frameworks")
let appEmbedFrameworksPhaseID = pbx.id("phase.app.embed.frameworks")
let coreSourcesPhaseID = pbx.id("phase.core.sources")
let coreResourcesPhaseID = pbx.id("phase.core.resources")
let coreFrameworksPhaseID = pbx.id("phase.core.frameworks")
let dependencyID = pbx.id("dependency.app.core")
let proxyID = pbx.id("proxy.app.core")
let coreFrameworkBuildID = pbx.id("build.core.framework")
let embeddedCoreFrameworkBuildID = pbx.id("build.core.framework.embed")
let projectConfigListID = pbx.id("config.project.list")
let appConfigListID = pbx.id("config.app.list")
let coreConfigListID = pbx.id("config.core.list")

func q(_ value: String) -> String {
    "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
}

func fileType(_ path: String) -> String {
    if path.hasSuffix(".swift") { return "sourcecode.swift" }
    if path.hasSuffix(".strings") { return "text.plist.strings" }
    if path.hasSuffix(".plist") { return "text.plist.xml" }
    if path.hasSuffix(".icns") { return "image.icns" }
    if path.hasSuffix(".xcassets") { return "folder.assetcatalog" }
    if path.hasSuffix(".json") { return "text.json" }
    if path.hasSuffix(".md") { return "text" }
    return "file"
}

let allFiles = coreSources + appSources + resources + packaging + assetCatalogs
let fileIDs = Dictionary(uniqueKeysWithValues: allFiles.map { ($0, pbx.id("file.\($0)")) })
let sourceBuildIDs = Dictionary(uniqueKeysWithValues: (coreSources + appSources).map { ($0, pbx.id("build.\($0)")) })
let resourceBuildIDs = Dictionary(uniqueKeysWithValues: resources.map { ($0, pbx.id("build.\($0)")) } + packaging.filter { !($0 as NSString).lastPathComponent.hasPrefix("Info") || !$0.hasSuffix(".plist") }.map { ($0, pbx.id("build.\($0)")) } + assetCatalogs.map { ($0, pbx.id("build.\($0)")) })

var out = """
// !$*UTF8*$!
{
\tarchiveVersion = 1;
\tclasses = {
\t};
\tobjectVersion = 56;
\tobjects = {

"""

for path in coreSources + appSources {
    out += "\t\t\(sourceBuildIDs[path]!) /* \((path as NSString).lastPathComponent) in Sources */ = {isa = PBXBuildFile; fileRef = \(fileIDs[path]!) /* \((path as NSString).lastPathComponent) */; };\n"
}
for path in resources + packaging + assetCatalogs where !((path as NSString).lastPathComponent.hasPrefix("Info") && path.hasSuffix(".plist")) {
    out += "\t\t\(resourceBuildIDs[path]!) /* \((path as NSString).lastPathComponent) in Resources */ = {isa = PBXBuildFile; fileRef = \(fileIDs[path]!) /* \((path as NSString).lastPathComponent) */; };\n"
}
out += "\t\t\(coreFrameworkBuildID) /* KotobaCoreCore.framework in Frameworks */ = {isa = PBXBuildFile; fileRef = \(coreProductID) /* KotobaCoreCore.framework */; };\n\n"
out += "\t\t\(embeddedCoreFrameworkBuildID) /* KotobaCoreCore.framework in Embed Frameworks */ = {isa = PBXBuildFile; fileRef = \(coreProductID) /* KotobaCoreCore.framework */; settings = {ATTRIBUTES = (CodeSignOnCopy, RemoveHeadersOnCopy, ); }; };\n\n"

for path in allFiles {
    out += "\t\t\(fileIDs[path]!) /* \((path as NSString).lastPathComponent) */ = {isa = PBXFileReference; lastKnownFileType = \(fileType(path)); path = \(q(path)); sourceTree = SOURCE_ROOT; };\n"
}
out += "\t\t\(appProductID) /* KotobaCore.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = KotobaCore.app; sourceTree = BUILT_PRODUCTS_DIR; };\n"
out += "\t\t\(coreProductID) /* KotobaCoreCore.framework */ = {isa = PBXFileReference; explicitFileType = wrapper.framework; includeInIndex = 0; path = KotobaCoreCore.framework; sourceTree = BUILT_PRODUCTS_DIR; };\n\n"

func group(_ id: String, name: String, children: [String]) -> String {
    """
\t\t\(id) /* \(name) */ = {
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\(children.map { "\t\t\t\t\($0)," }.joined(separator: "\n"))
\t\t\t);
\t\t\tname = \(q(name));
\t\t\tsourceTree = "<group>";
\t\t};

"""
}

out += group(mainGroupID, name: "KotobaCore", children: [
    "\(sourcesGroupID) /* Sources */",
    "\(resourcesGroupID) /* Resources */",
    "\(packagingGroupID) /* Packaging */",
    "\(productsGroupID) /* Products */"
])
out += group(sourcesGroupID, name: "Sources", children: (coreSources + appSources).map { "\(fileIDs[$0]!) /* \($0) */" })
out += group(resourcesGroupID, name: "Resources", children: resources.map { "\(fileIDs[$0]!) /* \($0) */" })
out += group(packagingGroupID, name: "Packaging", children: (packaging + assetCatalogs).map { "\(fileIDs[$0]!) /* \($0) */" })
out += group(productsGroupID, name: "Products", children: [
    "\(appProductID) /* KotobaCore.app */",
    "\(coreProductID) /* KotobaCoreCore.framework */"
])

func phase(_ id: String, isa: String, name: String, files: [String]) -> String {
    """
\t\t\(id) /* \(name) */ = {
\t\t\tisa = \(isa);
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
\(files.map { "\t\t\t\t\($0)," }.joined(separator: "\n"))
\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};

"""
}

out += phase(appSourcesPhaseID, isa: "PBXSourcesBuildPhase", name: "Sources", files: appSources.map { sourceBuildIDs[$0]! })
out += phase(coreSourcesPhaseID, isa: "PBXSourcesBuildPhase", name: "Sources", files: coreSources.map { sourceBuildIDs[$0]! })
out += phase(appResourcesPhaseID, isa: "PBXResourcesBuildPhase", name: "Resources", files: resources.compactMap { resourceBuildIDs[$0] } + packaging.compactMap { resourceBuildIDs[$0] } + assetCatalogs.compactMap { resourceBuildIDs[$0] })
out += phase(coreResourcesPhaseID, isa: "PBXResourcesBuildPhase", name: "Resources", files: [])
out += phase(appFrameworksPhaseID, isa: "PBXFrameworksBuildPhase", name: "Frameworks", files: [coreFrameworkBuildID])
out += phase(coreFrameworksPhaseID, isa: "PBXFrameworksBuildPhase", name: "Frameworks", files: [])
out += """
\t\t\(appEmbedFrameworksPhaseID) /* Embed Frameworks */ = {
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 10;
\t\t\tfiles = (
\t\t\t\t\(embeddedCoreFrameworkBuildID),
\t\t\t);
\t\t\tname = "Embed Frameworks";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t};

"""

out += """
\t\t\(proxyID) /* PBXContainerItemProxy */ = {
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = \(projectID) /* Project object */;
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = \(coreTargetID);
\t\t\tremoteInfo = KotobaCoreCore;
\t\t};
\t\t\(dependencyID) /* PBXTargetDependency */ = {
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = \(coreTargetID) /* KotobaCoreCore */;
\t\t\ttargetProxy = \(proxyID) /* PBXContainerItemProxy */;
\t\t};

"""

func target(_ id: String, name: String, phases: [String], dependencies: [String], configList: String, product: String, productType: String) -> String {
    """
\t\t\(id) /* \(name) */ = {
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = \(configList) /* Build configuration list for PBXNativeTarget "\(name)" */;
\t\t\tbuildPhases = (
\(phases.map { "\t\t\t\t\($0)," }.joined(separator: "\n"))
\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
\(dependencies.map { "\t\t\t\t\($0)," }.joined(separator: "\n"))
\t\t\t);
\t\t\tname = \(name);
\t\t\tproductName = \(name);
\t\t\tproductReference = \(product);
\t\t\tproductType = \(q(productType));
\t\t};

"""
}

out += target(appTargetID, name: "KotobaCore", phases: [appSourcesPhaseID, appFrameworksPhaseID, appResourcesPhaseID, appEmbedFrameworksPhaseID], dependencies: [dependencyID], configList: appConfigListID, product: "\(appProductID) /* KotobaCore.app */", productType: "com.apple.product-type.application")
out += target(coreTargetID, name: "KotobaCoreCore", phases: [coreSourcesPhaseID, coreFrameworksPhaseID, coreResourcesPhaseID], dependencies: [], configList: coreConfigListID, product: "\(coreProductID) /* KotobaCoreCore.framework */", productType: "com.apple.product-type.framework")

out += """
\t\t\(projectID) /* Project object */ = {
\t\t\tisa = PBXProject;
\t\t\tattributes = {
\t\t\t\tLastSwiftUpdateCheck = 2640;
\t\t\t\tLastUpgradeCheck = 2640;
\t\t\t};
\t\t\tbuildConfigurationList = \(projectConfigListID) /* Build configuration list for PBXProject "KotobaCore" */;
\t\t\tcompatibilityVersion = "Xcode 15.0";
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tru,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = \(mainGroupID);
\t\t\tproductRefGroup = \(productsGroupID) /* Products */;
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t\(coreTargetID) /* KotobaCoreCore */,
\t\t\t\t\(appTargetID) /* KotobaCore */,
\t\t\t);
\t\t};

"""

func config(_ id: String, name: String, settings: [String: String]) -> String {
    func settingKey(_ key: String) -> String {
        key.range(of: #"[^A-Za-z0-9_]"#, options: .regularExpression) == nil ? key : q(key)
    }
    let lines = settings.keys.sorted().map { "\t\t\t\t\(settingKey($0)) = \(settings[$0]!);" }.joined(separator: "\n")
    return """
\t\t\(id) /* \(name) */ = {
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {
\(lines)
\t\t\t};
\t\t\tname = \(name);
\t\t};

"""
}

let common = [
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_ENABLE_MODULES": "YES",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CODE_SIGN_STYLE": "Automatic",
    "IPHONEOS_DEPLOYMENT_TARGET": "17.0",
    "MACOSX_DEPLOYMENT_TARGET": "14.0",
    "SDKROOT": "auto",
    "SUPPORTED_PLATFORMS": "\"macosx iphoneos iphonesimulator\"",
    "SWIFT_VERSION": "6.0"
]
var projectDebug = common
projectDebug["SWIFT_ACTIVE_COMPILATION_CONDITIONS"] = "DEBUG"
projectDebug["SWIFT_OPTIMIZATION_LEVEL"] = "\"-Onone\""
var projectRelease = common
projectRelease["SWIFT_COMPILATION_MODE"] = "wholemodule"
projectRelease["DEPLOYMENT_POSTPROCESSING"] = "YES"
projectRelease["STRIP_INSTALLED_PRODUCT"] = "YES"
projectRelease["STRIP_STYLE"] = "debugging"

func targetSettings(bundleID: String, productName: String, infoPlist: String?, extra: [String: String] = [:]) -> [String: String] {
    var settings = common
    settings["PRODUCT_BUNDLE_IDENTIFIER"] = bundleID
    settings["PRODUCT_NAME"] = productName
    settings["MARKETING_VERSION"] = "1.0"
    settings["CURRENT_PROJECT_VERSION"] = "1"
    settings["OTHER_LDFLAGS"] = "\"$(inherited) -lsqlite3\""
    settings["LD_RUNPATH_SEARCH_PATHS"] = "\"$(inherited) @executable_path/../Frameworks @loader_path/Frameworks\""
    settings["INSTALL_PATH"] = "\"@rpath\""
    if let infoPlist {
        settings["GENERATE_INFOPLIST_FILE"] = "NO"
        settings["INFOPLIST_FILE"] = infoPlist
        settings["INFOPLIST_FILE[sdk=iphoneos*]"] = "Packaging/Info-iOS.plist"
        settings["INFOPLIST_FILE[sdk=iphonesimulator*]"] = "Packaging/Info-iOS.plist"
    } else {
        settings["GENERATE_INFOPLIST_FILE"] = "YES"
    }
    for (key, value) in extra {
        settings[key] = value
    }
    return settings
}

var appDebug = targetSettings(bundleID: "com.example.KotobaCore", productName: "\"$(TARGET_NAME)\"", infoPlist: "Packaging/Info.plist", extra: ["ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "TARGETED_DEVICE_FAMILY": "\"1,2\""])
let appRelease = targetSettings(bundleID: "com.example.KotobaCore", productName: "\"$(TARGET_NAME)\"", infoPlist: "Packaging/Info.plist", extra: ["ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon", "TARGETED_DEVICE_FAMILY": "\"1,2\""])
var coreDebug = targetSettings(bundleID: "com.example.KotobaCoreCore", productName: "\"$(TARGET_NAME)\"", infoPlist: nil, extra: ["SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG"])
let coreRelease = targetSettings(bundleID: "com.example.KotobaCoreCore", productName: "\"$(TARGET_NAME)\"", infoPlist: nil)

let projectDebugID = pbx.id("config.project.debug")
let projectReleaseID = pbx.id("config.project.release")
let appDebugID = pbx.id("config.app.debug")
let appReleaseID = pbx.id("config.app.release")
let coreDebugID = pbx.id("config.core.debug")
let coreReleaseID = pbx.id("config.core.release")
out += config(projectDebugID, name: "Debug", settings: projectDebug)
out += config(projectReleaseID, name: "Release", settings: projectRelease)
out += config(appDebugID, name: "Debug", settings: appDebug)
out += config(appReleaseID, name: "Release", settings: appRelease)
out += config(coreDebugID, name: "Debug", settings: coreDebug)
out += config(coreReleaseID, name: "Release", settings: coreRelease)

func configList(_ id: String, owner: String, debugID: String, releaseID: String) -> String {
    """
\t\t\(id) /* Build configuration list for \(owner) */ = {
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t\(debugID) /* Debug */,
\t\t\t\t\(releaseID) /* Release */,
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Release;
\t\t};

"""
}

out += configList(projectConfigListID, owner: "PBXProject \"KotobaCore\"", debugID: projectDebugID, releaseID: projectReleaseID)
out += configList(appConfigListID, owner: "PBXNativeTarget \"KotobaCore\"", debugID: appDebugID, releaseID: appReleaseID)
out += configList(coreConfigListID, owner: "PBXNativeTarget \"KotobaCoreCore\"", debugID: coreDebugID, releaseID: coreReleaseID)

out += """
\t};
\trootObject = \(projectID) /* Project object */;
}
"""

try out.write(to: projectDir.appendingPathComponent("project.pbxproj"), atomically: true, encoding: .utf8)
print(projectDir.path)
