// !$*UTF8*$!
{
    archiveVersion = 1;
    classes = {};
    objectVersion = 77;
    objects = {
        100000000000000000000001 = {
            isa = PBXProject;
            buildConfigurationList = 100000000000000000000009;
            compatibilityVersion = "Xcode 16.0";
            developmentRegion = en;
            knownRegions = (en, Base);
            mainGroup = 100000000000000000000002;
            productRefGroup = 100000000000000000000004;
            targets = (100000000000000000000006);
            preferredProjectObjectVersion = 77;
        };
        100000000000000000000002 = {
            isa = PBXGroup;
            children = (100000000000000000000003, 100000000000000000000004);
            sourceTree = "<group>";
        };
        100000000000000000000003 = {
            isa = PBXFileSystemSynchronizedRootGroup;
            path = Sources;
            sourceTree = "<group>";
        };
        100000000000000000000004 = {
            isa = PBXGroup;
            children = (100000000000000000000005);
            name = Products;
            sourceTree = "<group>";
        };
        100000000000000000000005 = {
            isa = PBXFileReference;
            explicitFileType = wrapper.application;
            path = __PROJECT_NAME__.app;
            sourceTree = BUILT_PRODUCTS_DIR;
        };
        100000000000000000000006 = {
            isa = PBXNativeTarget;
            buildConfigurationList = 10000000000000000000000A;
            buildPhases = (100000000000000000000007, 100000000000000000000008);
            buildRules = ();
            dependencies = ();
            fileSystemSynchronizedGroups = (100000000000000000000003);
            name = __PROJECT_NAME__;
            productName = __PROJECT_NAME__;
            productReference = 100000000000000000000005;
            productType = "com.apple.product-type.application";
        };
        100000000000000000000007 = { isa = PBXSourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };
        100000000000000000000008 = { isa = PBXResourcesBuildPhase; buildActionMask = 2147483647; files = (); runOnlyForDeploymentPostprocessing = 0; };
        100000000000000000000009 = { isa = XCConfigurationList; buildConfigurations = (10000000000000000000000B, 10000000000000000000000C); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
        10000000000000000000000A = { isa = XCConfigurationList; buildConfigurations = (10000000000000000000000D, 10000000000000000000000E); defaultConfigurationIsVisible = 0; defaultConfigurationName = Release; };
        10000000000000000000000B = { isa = XCBuildConfiguration; buildSettings = { ALWAYS_SEARCH_USER_PATHS = NO; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0; SWIFT_OPTIMIZATION_LEVEL = "-Onone"; }; name = Debug; };
        10000000000000000000000C = { isa = XCBuildConfiguration; buildSettings = { ALWAYS_SEARCH_USER_PATHS = NO; SDKROOT = iphoneos; IPHONEOS_DEPLOYMENT_TARGET = 17.0; SWIFT_VERSION = 5.0; }; name = Release; };
        10000000000000000000000D = { isa = XCBuildConfiguration; buildSettings = { GENERATE_INFOPLIST_FILE = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES; PRODUCT_BUNDLE_IDENTIFIER = "__APP_ID__"; PRODUCT_NAME = __PROJECT_NAME__; CURRENT_PROJECT_VERSION = 1; MARKETING_VERSION = 1.0; TARGETED_DEVICE_FAMILY = "1,2"; }; name = Debug; };
        10000000000000000000000E = { isa = XCBuildConfiguration; buildSettings = { GENERATE_INFOPLIST_FILE = YES; INFOPLIST_KEY_UILaunchScreen_Generation = YES; PRODUCT_BUNDLE_IDENTIFIER = "__APP_ID__"; PRODUCT_NAME = __PROJECT_NAME__; CURRENT_PROJECT_VERSION = 1; MARKETING_VERSION = 1.0; TARGETED_DEVICE_FAMILY = "1,2"; }; name = Release; };
    };
    rootObject = 100000000000000000000001;
}
