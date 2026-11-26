#!/usr/bin/env python3
"""Writes DuoChess.xcodeproj. Uses synchronized folders, so new files need no project edits."""
from pathlib import Path

IDS = {name: f"DC{index:022X}" for index, name in enumerate("""
project mainGroup products app widgets lib appRef widgetRef libRef
appTargetCfgs widgetCfgs libCfgs projectCfgs
projDebug projRelease appDebug appRelease widgetDebug widgetRelease libDebug libRelease
appSources appFrameworks appResources appEmbed widgetSources widgetFrameworks widgetResources libSources
groupApp groupShared groupWidgets groupBridge groupStockfish groupNetworks widgetPlistException
libBuildFile widgetEmbedFile proxyLib proxyWidget depLib depWidget
""".split(), start=1)}

def i(name):
    return IDS[name]

common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "CLANG_CXX_LANGUAGE_STANDARD": '"c++17"',
    "CLANG_CXX_LIBRARY": '"libc++"',
    "CODE_SIGN_STYLE": "Automatic",
    "DEVELOPMENT_TEAM": "9PZKTRDZ33",
    "IPHONEOS_DEPLOYMENT_TARGET": "26.0",
    "SDKROOT": "iphoneos",
    "SUPPORTED_PLATFORMS": '"iphoneos iphonesimulator"',
    "TARGETED_DEVICE_FAMILY": "1",
    "ARCHS": "arm64",
    "SWIFT_VERSION": "5.0",
    "CURRENT_PROJECT_VERSION": "1",
    "MARKETING_VERSION": "1.0",
}

def settings(values):
    return "\n".join(f"\t\t\t\t{key} = {value};" for key, value in values.items())

def config(name, label, values):
    return f"""\t\t{i(name)} /* {label} */ = {{
\t\t\tisa = XCBuildConfiguration;
\t\t\tbuildSettings = {{
{settings(values)}
\t\t\t}};
\t\t\tname = {label};
\t\t}};"""

project_debug = {**common, "ONLY_ACTIVE_ARCH": "YES", "ENABLE_TESTABILITY": "YES", "SWIFT_OPTIMIZATION_LEVEL": '"-Onone"', "GCC_OPTIMIZATION_LEVEL": "0", "DEBUG_INFORMATION_FORMAT": "dwarf", "SWIFT_ACTIVE_COMPILATION_CONDITIONS": '"DEBUG $(inherited)"'}
project_release = {**common, "SWIFT_COMPILATION_MODE": "wholemodule", "DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"'}

app = {
    "ASSETCATALOG_COMPILER_APPICON_NAME": "AppIcon",
    "ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS": "NO",
    "INFOPLIST_KEY_ITSAppUsesNonExemptEncryption": "NO",
    "INFOPLIST_KEY_LSApplicationCategoryType": '"public.app-category.board-games"',
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_KEY_CFBundleDisplayName": '"ChessFolio"',
    "INFOPLIST_KEY_NSCameraUsageDescription": '"Spectator Mode films your game while a viewer watches the board on the outer screen."',
    "INFOPLIST_KEY_NSMicrophoneUsageDescription": '"Spectator Mode records sound with the match video."',
    "INFOPLIST_KEY_NSSupportsLiveActivities": "YES",
    "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
    "INFOPLIST_KEY_UILaunchScreen_Generation": "YES",
    "INFOPLIST_KEY_UISupportedInterfaceOrientations": '"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
    "LD_RUNPATH_SEARCH_PATHS": '"@executable_path/Frameworks"',
    "OTHER_LDFLAGS": '"-lc++"',
    "PRODUCT_BUNDLE_IDENTIFIER": "com.aincradapps.duochess",
    "PRODUCT_NAME": '"$(TARGET_NAME)"',
    "SWIFT_EMIT_LOC_STRINGS": "NO",
    "SWIFT_OBJC_BRIDGING_HEADER": '"App/DuoChessLab-Bridging-Header.h"',
}
widget = {
    "GENERATE_INFOPLIST_FILE": "YES",
    "INFOPLIST_FILE": "Widgets/Info.plist",
    "INFOPLIST_KEY_CFBundleDisplayName": '"ChessFolio Widgets"',
    "LD_RUNPATH_SEARCH_PATHS": '"@executable_path/Frameworks @executable_path/../../Frameworks"',
    "PRODUCT_BUNDLE_IDENTIFIER": "com.aincradapps.duochess.widgets",
    "PRODUCT_NAME": '"$(TARGET_NAME)"',
    "SKIP_INSTALL": "YES",
    "SWIFT_EMIT_LOC_STRINGS": "NO",
}
# The same defines and CPU flags as Stockfish's armv8-dotprod Makefile target.
lib = {
    "GCC_OPTIMIZATION_LEVEL": "3",
    "GCC_PREPROCESSOR_DEFINITIONS": '"NDEBUG IS_64BIT USE_POPCNT USE_PTHREADS NNUE_EMBEDDING_OFF USE_NEON=8 USE_NEON_DOTPROD"',
    "GCC_WARN_INHIBIT_ALL_WARNINGS": "YES",
    "HEADER_SEARCH_PATHS": '"$(SRCROOT)/Engine/Stockfish/src $(SRCROOT)/Engine/Bridge"',
    "OTHER_CPLUSPLUSFLAGS": '"-march=armv8.2-a+dotprod -fno-exceptions"',
    "PRODUCT_NAME": '"$(TARGET_NAME)"',
    "SKIP_INSTALL": "YES",
}

def group(key, path):
    extra = ""
    if key == "groupWidgets":
        extra = f"\n\t\t\texceptions = (\n\t\t\t\t{i('widgetPlistException')},\n\t\t\t);"
    return f"""\t\t{i(key)} /* {path} */ = {{
\t\t\tisa = PBXFileSystemSynchronizedRootGroup;{extra}
\t\t\tpath = {path};
\t\t\tsourceTree = "<group>";
\t\t}};"""

def phase(key, isa, files=""):
    return f"""\t\t{i(key)} = {{
\t\t\tisa = {isa};
\t\t\tbuildActionMask = 2147483647;
\t\t\tfiles = (
{files}\t\t\t);
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};"""

def target(key, name, cfgs, phases, deps, groups, ref, product):
    join = lambda items: "".join(f"\t\t\t\t{i(item)},\n" for item in items)
    return f"""\t\t{i(key)} /* {name} */ = {{
\t\t\tisa = PBXNativeTarget;
\t\t\tbuildConfigurationList = {i(cfgs)};
\t\t\tbuildPhases = (
{join(phases)}\t\t\t);
\t\t\tbuildRules = (
\t\t\t);
\t\t\tdependencies = (
{join(deps)}\t\t\t);
\t\t\tfileSystemSynchronizedGroups = (
{join(groups)}\t\t\t);
\t\t\tname = {name};
\t\t\tproductName = {name};
\t\t\tproductReference = {i(ref)};
\t\t\tproductType = "{product}";
\t\t}};"""

def cfg_list(key, debug, release):
    return f"""\t\t{i(key)} = {{
\t\t\tisa = XCConfigurationList;
\t\t\tbuildConfigurations = (
\t\t\t\t{i(debug)},
\t\t\t\t{i(release)},
\t\t\t);
\t\t\tdefaultConfigurationIsVisible = 0;
\t\t\tdefaultConfigurationName = Debug;
\t\t}};"""

def proxy(key, target_key, name):
    return f"""\t\t{i(key)} = {{
\t\t\tisa = PBXContainerItemProxy;
\t\t\tcontainerPortal = {i('project')};
\t\t\tproxyType = 1;
\t\t\tremoteGlobalIDString = {i(target_key)};
\t\t\tremoteInfo = {name};
\t\t}};"""

def dep(key, target_key, proxy_key):
    return f"""\t\t{i(key)} = {{
\t\t\tisa = PBXTargetDependency;
\t\t\ttarget = {i(target_key)};
\t\t\ttargetProxy = {i(proxy_key)};
\t\t}};"""

text = f"""// !$*UTF8*$!
{{
\tarchiveVersion = 1;
\tclasses = {{
\t}};
\tobjectVersion = 77;
\tobjects = {{
\t\t{i('libBuildFile')} = {{isa = PBXBuildFile; fileRef = {i('libRef')}; }};
\t\t{i('widgetEmbedFile')} = {{isa = PBXBuildFile; fileRef = {i('widgetRef')}; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
\t\t{i('appRef')} = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = DuoChessLab.app; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{i('widgetRef')} = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = DuoChessWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{i('libRef')} = {{isa = PBXFileReference; explicitFileType = archive.ar; includeInIndex = 0; path = libStockfishCore.a; sourceTree = BUILT_PRODUCTS_DIR; }};
\t\t{i('widgetPlistException')} = {{
\t\t\tisa = PBXFileSystemSynchronizedBuildFileExceptionSet;
\t\t\tmembershipExceptions = (
\t\t\t\tInfo.plist,
\t\t\t);
\t\t\ttarget = {i('widgets')};
\t\t}};
{group('groupApp', 'App')}
{group('groupShared', 'Shared')}
{group('groupWidgets', 'Widgets')}
{group('groupBridge', 'Engine/Bridge')}
{group('groupStockfish', 'Engine/Stockfish/src')}
{group('groupNetworks', 'Engine/Networks')}
\t\t{i('mainGroup')} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{i('groupApp')},
\t\t\t\t{i('groupShared')},
\t\t\t\t{i('groupWidgets')},
\t\t\t\t{i('groupBridge')},
\t\t\t\t{i('groupStockfish')},
\t\t\t\t{i('groupNetworks')},
\t\t\t\t{i('products')},
\t\t\t);
\t\t\tsourceTree = "<group>";
\t\t}};
\t\t{i('products')} = {{
\t\t\tisa = PBXGroup;
\t\t\tchildren = (
\t\t\t\t{i('appRef')},
\t\t\t\t{i('widgetRef')},
\t\t\t\t{i('libRef')},
\t\t\t);
\t\t\tname = Products;
\t\t\tsourceTree = "<group>";
\t\t}};
{phase('appSources', 'PBXSourcesBuildPhase')}
{phase('appFrameworks', 'PBXFrameworksBuildPhase', f"{chr(9)*4}{i('libBuildFile')},{chr(10)}")}
{phase('appResources', 'PBXResourcesBuildPhase')}
\t\t{i('appEmbed')} = {{
\t\t\tisa = PBXCopyFilesBuildPhase;
\t\t\tbuildActionMask = 2147483647;
\t\t\tdstPath = "";
\t\t\tdstSubfolderSpec = 13;
\t\t\tfiles = (
\t\t\t\t{i('widgetEmbedFile')},
\t\t\t);
\t\t\tname = "Embed Foundation Extensions";
\t\t\trunOnlyForDeploymentPostprocessing = 0;
\t\t}};
{phase('widgetSources', 'PBXSourcesBuildPhase')}
{phase('widgetFrameworks', 'PBXFrameworksBuildPhase')}
{phase('widgetResources', 'PBXResourcesBuildPhase')}
{phase('libSources', 'PBXSourcesBuildPhase')}
{target('app', 'DuoChessLab', 'appTargetCfgs', ['appSources', 'appFrameworks', 'appResources', 'appEmbed'], ['depLib', 'depWidget'], ['groupApp', 'groupShared', 'groupNetworks'], 'appRef', 'com.apple.product-type.application')}
{target('widgets', 'DuoChessWidgets', 'widgetCfgs', ['widgetSources', 'widgetFrameworks', 'widgetResources'], [], ['groupShared', 'groupWidgets'], 'widgetRef', 'com.apple.product-type.app-extension')}
{target('lib', 'StockfishCore', 'libCfgs', ['libSources'], [], ['groupBridge', 'groupStockfish'], 'libRef', 'com.apple.product-type.library.static')}
{proxy('proxyLib', 'lib', 'StockfishCore')}
{proxy('proxyWidget', 'widgets', 'DuoChessWidgets')}
{dep('depLib', 'lib', 'proxyLib')}
{dep('depWidget', 'widgets', 'proxyWidget')}
\t\t{i('project')} = {{
\t\t\tisa = PBXProject;
\t\t\tattributes = {{
\t\t\t\tBuildIndependentTargetsInParallel = 1;
\t\t\t\tLastSwiftUpdateCheck = 2710;
\t\t\t\tLastUpgradeCheck = 2710;
\t\t\t}};
\t\t\tbuildConfigurationList = {i('projectCfgs')};
\t\t\tdevelopmentRegion = en;
\t\t\thasScannedForEncodings = 0;
\t\t\tknownRegions = (
\t\t\t\ten,
\t\t\t\tBase,
\t\t\t);
\t\t\tmainGroup = {i('mainGroup')};
\t\t\tminimizedProjectReferenceProxies = 1;
\t\t\tpreferredProjectObjectVersion = 77;
\t\t\tproductRefGroup = {i('products')};
\t\t\tprojectDirPath = "";
\t\t\tprojectRoot = "";
\t\t\ttargets = (
\t\t\t\t{i('app')},
\t\t\t\t{i('widgets')},
\t\t\t\t{i('lib')},
\t\t\t);
\t\t}};
{config('projDebug', 'Debug', project_debug)}
{config('projRelease', 'Release', project_release)}
{config('appDebug', 'Debug', app)}
{config('appRelease', 'Release', app)}
{config('widgetDebug', 'Debug', widget)}
{config('widgetRelease', 'Release', widget)}
{config('libDebug', 'Debug', lib)}
{config('libRelease', 'Release', lib)}
{cfg_list('projectCfgs', 'projDebug', 'projRelease')}
{cfg_list('appTargetCfgs', 'appDebug', 'appRelease')}
{cfg_list('widgetCfgs', 'widgetDebug', 'widgetRelease')}
{cfg_list('libCfgs', 'libDebug', 'libRelease')}
\t}};
\trootObject = {i('project')};
}}
"""
output = Path(__file__).resolve().parent.parent / "DuoChess.xcodeproj" / "project.pbxproj"
output.parent.mkdir(exist_ok=True)
output.write_text(text)
print(f"Wrote {output}")
