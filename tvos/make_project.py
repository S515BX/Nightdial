#!/usr/bin/env python3
"""Generates the Apple TV project (NightdialTV.xcodeproj), its scheme and the icon catalog, then checks the project file.

The Apple TV app shares the iPhone app's core: the files in SHARED come straight from ../ios/Nightdial, as do the asset
catalog's fonts, theme art and logo. Its own screens are in NightdialTV/. The layered icon's pictures come from
../brand/render-tv.js."""
import json, os, re

ROOT = os.path.dirname(os.path.abspath(__file__))
SHARED = ["AppModel.swift", "Components.swift", "DemoData.swift", "DemoScene.swift", "Emby.swift", "M3U.swift", "Models.swift",
          "OnDemandModel.swift", "Player.swift", "SceneData.swift", "Storage.swift", "Theme.swift", "VodPlayer.swift", "XtreamClient.swift"]
OWN = sorted(f for f in os.listdir(os.path.join(ROOT, "NightdialTV")) if f.endswith(".swift"))
TESTS = sorted(f for f in os.listdir(os.path.join(ROOT, "UITests")) if f.endswith(".swift"))
for f in SHARED:
    assert os.path.exists(os.path.join(ROOT, "..", "ios", "Nightdial", f)), f

n = [0]
def gid():
    n[0] += 1
    return "7D2B%020X" % n[0]
ids = {}
def i(k):
    if k not in ids: ids[k] = gid()
    return ids[k]

objects = []          # (section, text)
def add(section, text): objects.append((section, text))
def fmt(v, ind):
    t = "\t" * ind
    if isinstance(v, dict): return "{\n" + "".join(f"{t}\t{k} = {fmt(x, ind + 1)};\n" for k, x in v.items()) + t + "}"
    if isinstance(v, (list, tuple)): return "(\n" + "".join(f"{t}\t{fmt(x, ind + 1)},\n" for x in v) + t + ")"
    s = str(v)
    return s if re.fullmatch(r"[A-Za-z0-9_./]+", s) else '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'
def obj(key, isa, **fields): add(isa, f"\t\t{i(key)} /* {key} */ = {fmt({'isa': isa, **fields}, 2)};\n")

# files
for f in SHARED: obj("ref shared " + f, "PBXFileReference", lastKnownFileType="sourcecode.swift", name=f, path="../ios/Nightdial/" + f, sourceTree="SOURCE_ROOT")
for f in OWN: obj("ref own " + f, "PBXFileReference", lastKnownFileType="sourcecode.swift", path=f, sourceTree="<group>")
for f in TESTS: obj("ref test " + f, "PBXFileReference", lastKnownFileType="sourcecode.swift", path=f, sourceTree="<group>")
obj("ref shared assets", "PBXFileReference", lastKnownFileType="folder.assetcatalog", name="Shared.xcassets", path="../ios/Nightdial/Assets.xcassets", sourceTree="SOURCE_ROOT")
obj("ref icons", "PBXFileReference", lastKnownFileType="folder.assetcatalog", path="Icons.xcassets", sourceTree="<group>")
obj("ref plist", "PBXFileReference", lastKnownFileType="text.plist.xml", path="Info.plist", sourceTree="<group>")
obj("product app", "PBXFileReference", explicitFileType="wrapper.application", includeInIndex=0, path="NightdialTV.app", sourceTree="BUILT_PRODUCTS_DIR")
obj("product tests", "PBXFileReference", explicitFileType="wrapper.cfbundle", includeInIndex=0, path="NightdialTVUITests.xctest", sourceTree="BUILT_PRODUCTS_DIR")
app_files = [("shared " + f) for f in SHARED] + [("own " + f) for f in OWN]
for f in app_files + [("test " + f) for f in TESTS] + ["shared assets", "icons"]: obj("build " + f, "PBXBuildFile", fileRef=i("ref " + f))

# groups
obj("group shared", "PBXGroup", children=[i("ref shared " + f) for f in SHARED] + [i("ref shared assets")], name="Shared with iPhone", sourceTree="<group>")
obj("group own", "PBXGroup", children=[i("ref own " + f) for f in OWN] + [i("ref icons"), i("ref plist")], path="NightdialTV", sourceTree="<group>")
obj("group tests", "PBXGroup", children=[i("ref test " + f) for f in TESTS], path="UITests", sourceTree="<group>")
obj("group products", "PBXGroup", children=[i("product app"), i("product tests")], name="Products", sourceTree="<group>")
obj("group main", "PBXGroup", children=[i("group own"), i("group shared"), i("group tests"), i("group products")], sourceTree="<group>")

# phases
MASK = 2147483647
obj("sources app", "PBXSourcesBuildPhase", buildActionMask=MASK, files=[i("build " + f) for f in app_files], runOnlyForDeploymentPostprocessing=0)
obj("sources tests", "PBXSourcesBuildPhase", buildActionMask=MASK, files=[i("build test " + f) for f in TESTS], runOnlyForDeploymentPostprocessing=0)
for t in ("app", "tests"): obj("frameworks " + t, "PBXFrameworksBuildPhase", buildActionMask=MASK, files=[], runOnlyForDeploymentPostprocessing=0)
obj("resources app", "PBXResourcesBuildPhase", buildActionMask=MASK, files=[i("build shared assets"), i("build icons")], runOnlyForDeploymentPostprocessing=0)
obj("resources tests", "PBXResourcesBuildPhase", buildActionMask=MASK, files=[], runOnlyForDeploymentPostprocessing=0)
obj("embed vlc", "PBXShellScriptBuildPhase", buildActionMask=MASK, files=[], inputPaths=[], outputPaths=[], name="Put VLCKit inside the app", alwaysOutOfDate=1,
    runOnlyForDeploymentPostprocessing=0, shellPath="/bin/bash", shellScript="""set -euo pipefail
fw="$PROJECT_DIR/Vendor/vlc-$PLATFORM_NAME/TVVLCKit.framework"
[ -d "$fw" ] || { echo "error: run ./fetch-vlckit.sh first"; exit 1; }
to="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH"
mkdir -p "$to"
rsync -a --delete --exclude Headers --exclude PrivateHeaders --exclude Modules --exclude '*.bcsymbolmap' "$fw" "$to/"
if [ "${CODE_SIGNING_ALLOWED:-NO}" = YES ] && [ -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]; then
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --timestamp=none "$to/TVVLCKit.framework"
fi
""")

# targets
obj("target app", "PBXNativeTarget", buildConfigurationList=i("configs app"), buildPhases=[i("sources app"), i("frameworks app"), i("resources app"), i("embed vlc")],
    buildRules=[], dependencies=[], name="NightdialTV", productName="NightdialTV", productReference=i("product app"), productType="com.apple.product-type.application")
obj("proxy", "PBXContainerItemProxy", containerPortal=i("project"), proxyType=1, remoteGlobalIDString=i("target app"), remoteInfo="NightdialTV")
obj("dependency", "PBXTargetDependency", target=i("target app"), targetProxy=i("proxy"))
obj("target tests", "PBXNativeTarget", buildConfigurationList=i("configs tests"), buildPhases=[i("sources tests"), i("frameworks tests"), i("resources tests")],
    buildRules=[], dependencies=[i("dependency")], name="NightdialTVUITests", productName="NightdialTVUITests", productReference=i("product tests"),
    productType="com.apple.product-type.bundle.ui-testing")
obj("project", "PBXProject", attributes={"BuildIndependentTargetsInParallel": 1, "LastSwiftUpdateCheck": 1600, "LastUpgradeCheck": 1600,
    "TargetAttributes": {i("target app"): {"CreatedOnToolsVersion": "16.0"}, i("target tests"): {"CreatedOnToolsVersion": "16.0", "TestTargetID": i("target app")}}},
    buildConfigurationList=i("configs project"), compatibilityVersion="Xcode 14.0", developmentRegion="en", hasScannedForEncodings=0, knownRegions=["en", "Base"],
    mainGroup=i("group main"), productRefGroup=i("group products"), projectDirPath="", projectRoot="", targets=[i("target app"), i("target tests")])

# settings
common = {"ALWAYS_SEARCH_USER_PATHS": "NO", "CLANG_ENABLE_MODULES": "YES", "CLANG_ENABLE_OBJC_ARC": "YES", "ENABLE_STRICT_OBJC_MSGSEND": "YES",
          "ENABLE_USER_SCRIPT_SANDBOXING": "NO", "GCC_C_LANGUAGE_STANDARD": "gnu17", "SDKROOT": "appletvos", "TVOS_DEPLOYMENT_TARGET": "17.0",
          "SWIFT_VERSION": "5.0", "TARGETED_DEVICE_FAMILY": "3", "COPY_PHASE_STRIP": "NO"}
debug = {**common, "DEBUG_INFORMATION_FORMAT": "dwarf", "ENABLE_TESTABILITY": "YES", "GCC_OPTIMIZATION_LEVEL": "0", "ONLY_ACTIVE_ARCH": "YES",
         "GCC_PREPROCESSOR_DEFINITIONS": ["DEBUG=1", "$(inherited)"], "SWIFT_ACTIVE_COMPILATION_CONDITIONS": "DEBUG", "SWIFT_OPTIMIZATION_LEVEL": "-Onone"}
release = {**common, "DEBUG_INFORMATION_FORMAT": "dwarf-with-dsym", "ENABLE_NS_ASSERTIONS": "NO", "SWIFT_COMPILATION_MODE": "wholemodule", "VALIDATE_PRODUCT": "YES"}
vlc = "-ObjC -framework TVVLCKit -framework QuartzCore -framework CoreText -framework AVFoundation -framework Security -framework CFNetwork -framework AudioToolbox " \
      "-framework OpenGLES -framework CoreGraphics -framework VideoToolbox -framework CoreMedia -lc++ -lxml2 -lz -lbz2 -liconv"
app = {"ASSETCATALOG_COMPILER_APPICON_NAME": "App Icon & Top Shelf Image", "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME": "AccentColor",
       "CODE_SIGN_STYLE": "Automatic", "CURRENT_PROJECT_VERSION": "1", "DEVELOPMENT_TEAM": "",
       "FRAMEWORK_SEARCH_PATHS": ["$(inherited)", "$(PROJECT_DIR)/Vendor/vlc-$(PLATFORM_NAME)"], "GENERATE_INFOPLIST_FILE": "YES",
       "INFOPLIST_FILE": "NightdialTV/Info.plist", "INFOPLIST_KEY_CFBundleDisplayName": "Nightdial", "INFOPLIST_KEY_UIApplicationSceneManifest_Generation": "YES",
       "INFOPLIST_KEY_LSApplicationCategoryType": "public.app-category.entertainment", "INFOPLIST_KEY_UIUserInterfaceStyle": "Dark",
       "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks"], "MARKETING_VERSION": "1.0", "OTHER_LDFLAGS": ["$(inherited)"] + vlc.split(),
       "PRODUCT_BUNDLE_IDENTIFIER": "app.nightdial.tv", "PRODUCT_NAME": "$(TARGET_NAME)", "SWIFT_EMIT_LOC_STRINGS": "NO"}
tests = {"CODE_SIGN_STYLE": "Automatic", "DEVELOPMENT_TEAM": "", "GENERATE_INFOPLIST_FILE": "YES", "PRODUCT_BUNDLE_IDENTIFIER": "app.nightdial.tv.uitests",
         "PRODUCT_NAME": "$(TARGET_NAME)", "TEST_TARGET_NAME": "NightdialTV", "LD_RUNPATH_SEARCH_PATHS": ["$(inherited)", "@executable_path/Frameworks", "@loader_path/Frameworks"]}
for who, d, r in (("project", debug, release), ("app", app, app), ("tests", tests, tests)):
    obj(f"debug {who}", "XCBuildConfiguration", buildSettings=d, name="Debug")
    obj(f"release {who}", "XCBuildConfiguration", buildSettings=r, name="Release")
    obj(f"configs {who}", "XCConfigurationList", buildConfigurations=[i(f"debug {who}"), i(f"release {who}")], defaultConfigurationIsVisible=0, defaultConfigurationName="Release")

pbx = "// !$*UTF8*$!\n{\n\tarchiveVersion = 1;\n\tclasses = {\n\t};\n\tobjectVersion = 56;\n\tobjects = {\n"
for sec in sorted({s for s, _ in objects}):
    pbx += f"\n/* Begin {sec} section */\n" + "".join(t for s, t in objects if s == sec) + f"/* End {sec} section */\n"
pbx += f"\t}};\n\trootObject = {i('project')} /* Project object */;\n}}\n"

proj = os.path.join(ROOT, "NightdialTV.xcodeproj")
os.makedirs(os.path.join(proj, "project.xcworkspace"), exist_ok=True)
os.makedirs(os.path.join(proj, "xcshareddata", "xcschemes"), exist_ok=True)
open(os.path.join(proj, "project.pbxproj"), "w").write(pbx)
open(os.path.join(proj, "project.xcworkspace", "contents.xcworkspacedata"), "w").write(
    '<?xml version="1.0" encoding="UTF-8"?>\n<Workspace\n   version = "1.0">\n   <FileRef\n      location = "self:">\n   </FileRef>\n</Workspace>\n')
def ref(target, product): return (f'<BuildableReference BuildableIdentifier = "primary" BlueprintIdentifier = "{i(target)}" BuildableName = "{product}" '
                                  f'BlueprintName = "{product.split(".")[0]}" ReferencedContainer = "container:NightdialTV.xcodeproj"></BuildableReference>')
open(os.path.join(proj, "xcshareddata", "xcschemes", "NightdialTV.xcscheme"), "w").write(f'''<?xml version="1.0" encoding="UTF-8"?>
<Scheme LastUpgradeVersion = "1600" version = "1.7">
   <BuildAction parallelizeBuildables = "YES" buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry buildForTesting = "YES" buildForRunning = "YES" buildForProfiling = "YES" buildForArchiving = "YES" buildForAnalyzing = "YES">
            {ref("target app", "NightdialTV.app")}
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "" selectedLauncherIdentifier = "Xcode.IDEFoundation.Launcher.PosixSpawn" shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference skipped = "NO" parallelizable = "NO">
            {ref("target tests", "NightdialTVUITests.xctest")}
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction buildConfiguration = "Debug" selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB" selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB" launchStyle = "0" useCustomWorkingDirectory = "NO" ignoresPersistentStateOnLaunch = "NO" debugDocumentVersioning = "YES" allowLocationSimulation = "YES">
      <BuildableProductRunnable runnableDebuggingMode = "0">
         {ref("target app", "NightdialTV.app")}
      </BuildableProductRunnable>
   </LaunchAction>
</Scheme>
''')

# ---------- icon catalog ----------
icons = os.path.join(ROOT, "NightdialTV", "Icons.xcassets")
info = {"author": "xcode", "version": 1}
def jdump(path, o):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "w").write(json.dumps(o, indent=2) + "\n")
def images(folder, name, scales):
    d = os.path.join(brand, folder)
    for s in scales: assert os.path.exists(os.path.join(d, f"{name}@{s}x.png")), f"{folder}/{name}@{s}x.png (run node brand/render-tv.js)"
    jdump(os.path.join(d, "Contents.json"), {"images": [{"filename": f"{name}@{s}x.png", "idiom": "tv", "scale": f"{s}x"} for s in scales], "info": info})
jdump(os.path.join(icons, "Contents.json"), {"info": info})
brand = os.path.join(icons, "App Icon & Top Shelf Image.brandassets")
for stack, scales in (("App Icon", (1, 2)), ("App Icon - App Store", (1,))):
    for layer in ("Front", "Middle", "Back"):
        images(f"{stack}.imagestack/{layer}.imagestacklayer/Content.imageset", layer.lower(), scales)
        jdump(os.path.join(brand, f"{stack}.imagestack", f"{layer}.imagestacklayer", "Contents.json"), {"info": info})
    jdump(os.path.join(brand, f"{stack}.imagestack", "Contents.json"), {"info": info, "layers": [{"filename": f"{l}.imagestacklayer"} for l in ("Front", "Middle", "Back")]})
images("Top Shelf Image.imageset", "shelf", (1, 2))
images("Top Shelf Image Wide.imageset", "shelf-wide", (1, 2))
jdump(os.path.join(brand, "Contents.json"), {"assets": [
    {"filename": "App Icon - App Store.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "1280x768"},
    {"filename": "App Icon.imagestack", "idiom": "tv", "role": "primary-app-icon", "size": "400x240"},
    {"filename": "Top Shelf Image Wide.imageset", "idiom": "tv", "role": "top-shelf-image-wide", "size": "2320x720"},
    {"filename": "Top Shelf Image.imageset", "idiom": "tv", "role": "top-shelf-image", "size": "1920x720"}], "info": info})

# ---------- structural check ----------
defined = set(re.findall(r"^\t\t([0-9A-F]{24}) /\*.*?\*/ = \{", pbx, re.M))
missing = set(re.findall(r"\b([0-9A-F]{24})\b", pbx)) - defined
assert not missing, missing
assert pbx.count("{") == pbx.count("}") and pbx.count("(") == pbx.count(")"), "unbalanced"
print(f"NightdialTV.xcodeproj OK: {len(defined)} objects, {len(OWN)} TV files, {len(SHARED)} shared files, {len(TESTS)} test files")
