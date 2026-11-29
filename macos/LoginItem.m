#import "LoginItem.h"

static NSString *const BSAgentLabel = @"com.luminousquill.bluestarpet.macos.login";

@implementation BSLoginItem

+ (NSURL *)agentURL {
    NSURL *directory = [NSFileManager.defaultManager URLForDirectory:NSLibraryDirectory
        inDomain:NSUserDomainMask appropriateForURL:nil create:NO error:NULL];
    return [[directory URLByAppendingPathComponent:@"LaunchAgents" isDirectory:YES]
        URLByAppendingPathComponent:[BSAgentLabel stringByAppendingString:@".plist"]];
}

+ (NSDictionary *)ownedAgentAtURL:(NSURL *)url {
    NSDictionary *agent = [NSDictionary dictionaryWithContentsOfURL:url];
    NSArray *arguments = agent[@"ProgramArguments"];
    if (![agent[@"Label"] isEqual:BSAgentLabel] || ![arguments isKindOfClass:NSArray.class] ||
        arguments.count != 4 || ![arguments[0] isEqual:@"/usr/bin/open"] ||
        ![arguments[1] isEqual:@"-g"] || ![arguments[2] isEqual:@"-a"] ||
        ![arguments[3] isKindOfClass:NSString.class]) return nil;
    return agent;
}

+ (BOOL)isEnabled {
    return [self ownedAgentAtURL:[self agentURL]] != nil;
}

+ (BOOL)setError:(NSError **)error description:(NSString *)description {
    if (error) *error = [NSError errorWithDomain:BSAgentLabel code:1
        userInfo:@{NSLocalizedDescriptionKey:description}];
    return NO;
}

+ (BOOL)setEnabled:(BOOL)enabled error:(NSError **)error {
    NSFileManager *manager = NSFileManager.defaultManager;
    NSURL *url = [self agentURL];
    if (!url) return [self setError:error description:@"无法找到当前用户的 Library 文件夹。"];
    NSDictionary *existing = [manager attributesOfItemAtPath:url.path error:NULL];
    if (existing && (![existing[NSFileType] isEqual:NSFileTypeRegular] || ![self ownedAgentAtURL:url]))
        return [self setError:error description:@"登录启动文件已被其他配置占用。"];
    if (!enabled) return !existing || [manager removeItemAtURL:url error:error];

    NSBundle *bundle = NSBundle.mainBundle;
    NSString *path = bundle.bundleURL.URLByResolvingSymlinksInPath.path;
    if (![path.pathExtension.lowercaseString isEqual:@"app"] ||
        [path.pathComponents containsObject:@"AppTranslocation"] || ![manager isExecutableFileAtPath:bundle.executablePath])
        return [self setError:error description:@"请将蓝星移动到“应用程序”文件夹，从该位置打开后再开启登录启动。"];

    if (![manager createDirectoryAtURL:url.URLByDeletingLastPathComponent
        withIntermediateDirectories:YES attributes:nil error:error]) return NO;
    NSDictionary *agent = @{
        @"Label":BSAgentLabel,
        @"ProgramArguments":@[@"/usr/bin/open", @"-g", @"-a", path],
        @"RunAtLoad":@YES,
        @"LimitLoadToSessionType":@"Aqua"
    };
    NSData *data = [NSPropertyListSerialization dataWithPropertyList:agent format:NSPropertyListXMLFormat_v1_0
        options:0 error:error];
    return data && [data writeToURL:url options:NSDataWritingAtomic error:error];
}

@end

