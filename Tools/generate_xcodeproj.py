#!/usr/bin/env python3
"""Regenerates AidokuWatch.xcodeproj/project.pbxproj from the files on disk.

Usage:  python Tools/generate_xcodeproj.py

The project is a single watchOS app target (watchOS 8.0+, Series 3 compatible).
All Swift files under AidokuWatch/ are added to the Sources phase, the asset
catalog to Resources. Deterministic UUIDs keep the diff stable.
"""

import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
APP_DIR = os.path.join(ROOT, "AidokuWatch")
PROJECT_DIR = os.path.join(ROOT, "AidokuWatch.xcodeproj")
PROJECT_NAME = "AidokuWatch"
BUNDLE_ID = "app.aidoku.watch"


def uid(key):
    return hashlib.md5(key.encode("utf-8")).hexdigest().upper()[:24]


def collect_files():
    files = []
    for dirpath, dirnames, filenames in os.walk(APP_DIR):
        dirnames.sort()
        for name in sorted(filenames):
            if name.endswith(".swift"):
                rel = os.path.relpath(os.path.join(dirpath, name), APP_DIR)
                files.append(rel.replace("\\", "/"))
    files.append("Info.plist")
    files.append("Assets.xcassets")
    return sorted(files)


def file_type(name):
    if name.endswith(".swift"):
        return "sourcecode.swift"
    if name.endswith(".xcassets"):
        return "folder.assetcatalog"
    if name.endswith(".plist"):
        return "text.plist.xml"
    return "text"


def build_tree(files):
    tree = {}
    for rel in files:
        parts = rel.split("/")
        node = tree
        for part in parts[:-1]:
            node = node.setdefault(part, {})
        node.setdefault("__files__", []).append(parts[-1])
    return tree


def render_group_children(node, prefix):
    lines = []
    for name in sorted(k for k in node if k != "__files__"):
        child_prefix = prefix + "/" + name if prefix else name
        lines.append((uid("group:" + child_prefix), name))
    for name in sorted(node.get("__files__", [])):
        lines.append((uid("file:" + (prefix + "/" + name if prefix else name)), name))
    return lines


def render_groups(node, prefix, indent, out):
    for name in sorted(k for k in node if k != "__files__"):
        child_prefix = prefix + "/" + name if prefix else name
        group_id = uid("group:" + child_prefix)
        out.append(indent + group_id + " /* %s */ = {" % name)
        out.append(indent + "\tisa = PBXGroup;")
        out.append(indent + "\tchildren = (")
        for child_id, child_name in render_group_children(node[name], child_prefix):
            out.append(indent + "\t\t%s /* %s */," % (child_id, child_name))
        out.append(indent + "\t);")
        out.append(indent + "\tpath = %s;" % name)
        out.append(indent + '\tsourceTree = "<group>";')
        out.append(indent + "};")
        render_groups(node[name], child_prefix, indent, out)


def main():
    files = collect_files()
    swift_files = [f for f in files if f.endswith(".swift")]
    tree = build_tree(files)

    target_id = uid("target:" + PROJECT_NAME)
    product_id = uid("product:" + PROJECT_NAME)
    project_id = uid("project:" + PROJECT_NAME)
    main_group_id = uid("group:__main__")
    products_group_id = uid("group:__products__")
    sources_phase_id = uid("phase:sources")
    frameworks_phase_id = uid("phase:frameworks")
    resources_phase_id = uid("phase:resources")
    project_config_list_id = uid("configlist:project")
    target_config_list_id = uid("configlist:target")
    project_debug_id = uid("config:project:debug")
    project_release_id = uid("config:project:release")
    target_debug_id = uid("config:target:debug")
    target_release_id = uid("config:target:release")

    out = []
    out.append("// !$*UTF8*$!")
    out.append("{")
    out.append("\tarchiveVersion = 1;")
    out.append("\tclasses = {")
    out.append("\t};")
    out.append("\tobjectVersion = 56;")
    out.append("\tobjects = {")

    # Build files
    out.append("")
    out.append("/* Begin PBXBuildFile section */")
    for rel in swift_files + ["Assets.xcassets"]:
        base = rel.split("/")[-1]
        phase = "Sources" if rel.endswith(".swift") else "Resources"
        out.append("\t\t%s /* %s in %s */ = {isa = PBXBuildFile; fileRef = %s /* %s */; };"
                   % (uid("build:" + rel), base, phase, uid("file:" + rel), base))
    out.append("/* End PBXBuildFile section */")

    # File references
    out.append("")
    out.append("/* Begin PBXFileReference section */")
    for rel in files:
        base = rel.split("/")[-1]
        out.append("\t\t%s /* %s */ = {isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; };"
                   % (uid("file:" + rel), base, file_type(base), base))
    out.append("\t\t%s /* %s.app */ = {isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = %s.app; sourceTree = BUILT_PRODUCTS_DIR; };"
               % (product_id, PROJECT_NAME, PROJECT_NAME))
    out.append("/* End PBXFileReference section */")

    # Frameworks phase
    out.append("")
    out.append("/* Begin PBXFrameworksBuildPhase section */")
    out.append("\t\t%s /* Frameworks */ = {" % frameworks_phase_id)
    out.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXFrameworksBuildPhase section */")

    # Groups
    out.append("")
    out.append("/* Begin PBXGroup section */")
    out.append("\t\t%s = {" % main_group_id)
    out.append("\t\t\tisa = PBXGroup;")
    out.append("\t\t\tchildren = (")
    out.append("\t\t\t\t%s /* %s */," % (uid("group:" + PROJECT_NAME), PROJECT_NAME))
    out.append("\t\t\t\t%s /* Products */," % products_group_id)
    out.append("\t\t\t);")
    out.append("\t\t\tsourceTree = \"<group>\";")
    out.append("\t\t};")
    out.append("\t\t%s /* Products */ = {" % products_group_id)
    out.append("\t\t\tisa = PBXGroup;")
    out.append("\t\t\tchildren = (")
    out.append("\t\t\t\t%s /* %s.app */," % (product_id, PROJECT_NAME))
    out.append("\t\t\t);")
    out.append("\t\t\tname = Products;")
    out.append("\t\t\tsourceTree = \"<group>\";")
    out.append("\t\t};")
    out.append("\t\t%s /* %s */ = {" % (uid("group:" + PROJECT_NAME), PROJECT_NAME))
    out.append("\t\t\tisa = PBXGroup;")
    out.append("\t\t\tchildren = (")
    # File reference IDs are keyed by the path relative to AidokuWatch/ (the
    # same key the PBXFileReference section uses), so the group tree must use
    # that prefix too - otherwise every child points at a dangling ID and
    # Xcode resolves all sources against the project root.
    for child_id, child_name in render_group_children(tree, ""):
        out.append("\t\t\t\t%s /* %s */," % (child_id, child_name))
    out.append("\t\t\t);")
    out.append("\t\t\tpath = %s;" % PROJECT_NAME)
    out.append("\t\t\tsourceTree = \"<group>\";")
    out.append("\t\t};")
    render_groups(tree, "", "\t\t", out)
    out.append("/* End PBXGroup section */")

    # Native target
    out.append("")
    out.append("/* Begin PBXNativeTarget section */")
    out.append("\t\t%s /* %s */ = {" % (target_id, PROJECT_NAME))
    out.append("\t\t\tisa = PBXNativeTarget;")
    out.append("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"%s\" */;"
               % (target_config_list_id, PROJECT_NAME))
    out.append("\t\t\tbuildPhases = (")
    out.append("\t\t\t\t%s /* Sources */," % sources_phase_id)
    out.append("\t\t\t\t%s /* Frameworks */," % frameworks_phase_id)
    out.append("\t\t\t\t%s /* Resources */," % resources_phase_id)
    out.append("\t\t\t);")
    out.append("\t\t\tbuildRules = (")
    out.append("\t\t\t);")
    out.append("\t\t\tdependencies = (")
    out.append("\t\t\t);")
    out.append("\t\t\tname = %s;" % PROJECT_NAME)
    out.append("\t\t\tproductName = %s;" % PROJECT_NAME)
    out.append("\t\t\tproductReference = %s /* %s.app */;" % (product_id, PROJECT_NAME))
    out.append("\t\t\tproductType = \"com.apple.product-type.application\";")
    out.append("\t\t};")
    out.append("/* End PBXNativeTarget section */")

    # Project
    out.append("")
    out.append("/* Begin PBXProject section */")
    out.append("\t\t%s /* Project object */ = {" % project_id)
    out.append("\t\t\tisa = PBXProject;")
    out.append("\t\t\tattributes = {")
    out.append("\t\t\t\tLastSwiftUpdateCheck = 1400;")
    out.append("\t\t\t\tLastUpgradeCheck = 1400;")
    out.append("\t\t\t\tTargetAttributes = {")
    out.append("\t\t\t\t\t%s = {" % target_id)
    out.append("\t\t\t\t\t\tCreatedOnToolsVersion = 14.0;")
    out.append("\t\t\t\t\t};")
    out.append("\t\t\t\t};")
    out.append("\t\t\t};")
    out.append("\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"%s\" */;"
               % (project_config_list_id, PROJECT_NAME))
    out.append("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    out.append("\t\t\tdevelopmentRegion = en;")
    out.append("\t\t\thasScannedForEncodings = 0;")
    out.append("\t\t\tknownRegions = (")
    out.append("\t\t\t\ten,")
    out.append("\t\t\t\tBase,")
    out.append("\t\t\t);")
    out.append("\t\t\tmainGroup = %s;" % main_group_id)
    out.append("\t\t\tproductRefGroup = %s /* Products */;" % products_group_id)
    out.append("\t\t\tprojectDirPath = \"\";")
    out.append("\t\t\tprojectRoot = \"\";")
    out.append("\t\t\ttargets = (")
    out.append("\t\t\t\t%s /* %s */," % (target_id, PROJECT_NAME))
    out.append("\t\t\t);")
    out.append("\t\t};")
    out.append("/* End PBXProject section */")

    # Resources phase
    out.append("")
    out.append("/* Begin PBXResourcesBuildPhase section */")
    out.append("\t\t%s /* Resources */ = {" % resources_phase_id)
    out.append("\t\t\tisa = PBXResourcesBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    out.append("\t\t\t\t%s /* Assets.xcassets in Resources */," % uid("build:Assets.xcassets"))
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXResourcesBuildPhase section */")

    # Sources phase
    out.append("")
    out.append("/* Begin PBXSourcesBuildPhase section */")
    out.append("\t\t%s /* Sources */ = {" % sources_phase_id)
    out.append("\t\t\tisa = PBXSourcesBuildPhase;")
    out.append("\t\t\tbuildActionMask = 2147483647;")
    out.append("\t\t\tfiles = (")
    for rel in swift_files:
        base = rel.split("/")[-1]
        out.append("\t\t\t\t%s /* %s in Sources */," % (uid("build:" + rel), base))
    out.append("\t\t\t);")
    out.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    out.append("\t\t};")
    out.append("/* End PBXSourcesBuildPhase section */")

    # Build configurations
    out.append("")
    out.append("/* Begin XCBuildConfiguration section */")

    project_common = [
        "ALWAYS_SEARCH_USER_PATHS = NO;",
        "CLANG_ANALYZER_NONNULL = YES;",
        "CLANG_ENABLE_MODULES = YES;",
        "CLANG_ENABLE_OBJC_ARC = YES;",
        "CLANG_WARN_BOOL_CONVERSION = YES;",
        "CLANG_WARN_CONSTANT_CONVERSION = YES;",
        "CLANG_WARN_DOCUMENTATION_COMMENTS = YES;",
        "CLANG_WARN_EMPTY_BODY = YES;",
        "CLANG_WARN_ENUM_CONVERSION = YES;",
        "CLANG_WARN_INFINITE_RECURSION = YES;",
        "CLANG_WARN_INT_CONVERSION = YES;",
        "CLANG_WARN_SUSPICIOUS_MOVE = YES;",
        "CLANG_WARN_UNREACHABLE_CODE = YES;",
        "COPY_PHASE_STRIP = NO;",
        "ENABLE_STRICT_OBJC_MSGSEND = YES;",
        "GCC_C_LANGUAGE_STANDARD = gnu11;",
        "GCC_NO_COMMON_BLOCKS = YES;",
        "GCC_WARN_64_TO_32_BIT_CONVERSION = YES;",
        "GCC_WARN_ABOUT_RETURN_TYPE = YES;",
        "GCC_WARN_UNDECLARED_SELECTOR = YES;",
        "GCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;",
        "GCC_WARN_UNUSED_FUNCTION = YES;",
        "GCC_WARN_UNUSED_VARIABLE = YES;",
        "SDKROOT = watchos;",
        "WATCHOS_DEPLOYMENT_TARGET = 8.0;",
    ]

    def configuration(config_id, name, settings, indent="\t\t\t"):
        out.append("\t\t%s /* %s */ = {" % (config_id, name))
        out.append("\t\t\tisa = XCBuildConfiguration;")
        out.append("\t\t\tbuildSettings = {")
        for setting in settings:
            out.append(indent + setting)
        out.append("\t\t\t};")
        out.append("\t\t\tname = %s;" % name)
        out.append("\t\t};")

    debug_settings = project_common + [
        "DEBUG_INFORMATION_FORMAT = dwarf;",
        "ENABLE_TESTABILITY = YES;",
        "GCC_DYNAMIC_NO_PIC = NO;",
        "GCC_OPTIMIZATION_LEVEL = 0;",
        "GCC_PREPROCESSOR_DEFINITIONS = (",
        "    \"DEBUG=1\",",
        "    \"$(inherited)\",",
        ");",
        "MTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;",
        "ONLY_ACTIVE_ARCH = YES;",
        "SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;",
        "SWIFT_OPTIMIZATION_LEVEL = \"-Onone\";",
    ]
    release_settings = project_common + [
        "DEBUG_INFORMATION_FORMAT = \"dwarf-with-dsym\";",
        "ENABLE_NS_ASSERTIONS = NO;",
        "GCC_OPTIMIZATION_LEVEL = s;",
        "MTL_ENABLE_DEBUG_INFO = NO;",
        "SWIFT_COMPILATION_MODE = wholemodule;",
        "SWIFT_OPTIMIZATION_LEVEL = \"-O\";",
        "VALIDATE_PRODUCT = YES;",
    ]
    configuration(project_debug_id, "Debug", debug_settings)
    configuration(project_release_id, "Release", release_settings)

    target_settings = [
        "ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;",
        "ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;",
        "CODE_SIGN_STYLE = Automatic;",
        "CURRENT_PROJECT_VERSION = 1;",
        "ENABLE_PREVIEWS = YES;",
        "GENERATE_INFOPLIST_FILE = NO;",
        "INFOPLIST_FILE = AidokuWatch/Info.plist;",
        "LD_RUNPATH_SEARCH_PATHS = (",
        "    \"$(inherited)\",",
        "    \"@executable_path/Frameworks\",",
        ");",
        "MARKETING_VERSION = 1.0;",
        "PRODUCT_BUNDLE_IDENTIFIER = %s;" % BUNDLE_ID,
        "PRODUCT_NAME = \"$(TARGET_NAME)\";",
        "SKIP_INSTALL = NO;",
        "SWIFT_VERSION = 5.0;",
        "TARGETED_DEVICE_FAMILY = 4;",
        "WATCHOS_DEPLOYMENT_TARGET = 8.0;",
    ]
    configuration(target_debug_id, "Debug", target_settings)
    configuration(target_release_id, "Release", target_settings)
    out.append("/* End XCBuildConfiguration section */")

    # Configuration lists
    out.append("")
    out.append("/* Begin XCConfigurationList section */")
    out.append("\t\t%s /* Build configuration list for PBXProject \"%s\" */ = {" % (project_config_list_id, PROJECT_NAME))
    out.append("\t\t\tisa = XCConfigurationList;")
    out.append("\t\t\tbuildConfigurations = (")
    out.append("\t\t\t\t%s /* Debug */," % project_debug_id)
    out.append("\t\t\t\t%s /* Release */," % project_release_id)
    out.append("\t\t\t);")
    out.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    out.append("\t\t\tdefaultConfigurationName = Release;")
    out.append("\t\t};")
    out.append("\t\t%s /* Build configuration list for PBXNativeTarget \"%s\" */ = {" % (target_config_list_id, PROJECT_NAME))
    out.append("\t\t\tisa = XCConfigurationList;")
    out.append("\t\t\tbuildConfigurations = (")
    out.append("\t\t\t\t%s /* Debug */," % target_debug_id)
    out.append("\t\t\t\t%s /* Release */," % target_release_id)
    out.append("\t\t\t);")
    out.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    out.append("\t\t\tdefaultConfigurationName = Release;")
    out.append("\t\t};")
    out.append("/* End XCConfigurationList section */")

    out.append("\t};")
    out.append("\trootObject = %s /* Project object */;" % project_id)
    out.append("}")

    os.makedirs(PROJECT_DIR, exist_ok=True)
    with open(os.path.join(PROJECT_DIR, "project.pbxproj"), "w", encoding="utf-8", newline="\n") as handle:
        handle.write("\n".join(out) + "\n")

    # Workspace metadata
    workspace_dir = os.path.join(PROJECT_DIR, "project.xcworkspace")
    os.makedirs(workspace_dir, exist_ok=True)
    with open(os.path.join(workspace_dir, "contents.xcworkspacedata"), "w", encoding="utf-8", newline="\n") as handle:
        handle.write('<?xml version="1.0" encoding="UTF-8"?>\n'
                     '<Workspace version = "1.0">\n'
                     '   <FileRef location = "self:">\n'
                     '   </FileRef>\n'
                     '</Workspace>\n')

    # Patch the shared scheme with the deterministic target id.
    scheme = os.path.join(PROJECT_DIR, "xcshareddata", "xcschemes", PROJECT_NAME + ".xcscheme")
    if os.path.exists(scheme):
        with open(scheme, "r", encoding="utf-8") as handle:
            content = handle.read()
        content = content.replace("TARGET_ID_PLACEHOLDER", target_id)
        with open(scheme, "w", encoding="utf-8", newline="\n") as handle:
            handle.write(content)

    print("Generated project with %d Swift files (%d file references)."
          % (len(swift_files), len(files) + 1))


if __name__ == "__main__":
    main()
