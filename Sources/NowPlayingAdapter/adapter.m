// Модуль «Сейчас играет» для Coddy (R-007).
//
// macOS отдаёт данные закрытого MediaRemote только системным программам, поэтому Coddy
// загружает этот модуль внутрь /usr/bin/perl:
//     /usr/bin/perl -e 'require DynaLoader; DynaLoader::dl_load_file($ARGV[0]) or die; sleep' CoddyNowPlaying.dylib <папка для обложек>
// Всё работает на своей очереди: конструктор библиотеки только запускает её и сразу возвращает управление
// (внутри конструктора macOS держит блокировку загрузчика — MediaRemote, подгружая что-то для обложки,
// встал бы намертво), а perl после загрузки просто спит.
// Модуль слушает события MediaRemote (без опроса) и при каждом изменении пишет в stdout строку JSON:
//     {"pid":123,"playing":true,"title":"…","artist":"…","album":"…","duration":164.4,
//      "elapsed":12.3,"rate":1,"timestamp":1765112305.1,"artwork":"/…/artwork-<id>.jpg"}
// Команды читает из stdin по строке: play, pause, toggle, next, previous, refresh, seek <секунды>.
// stdin закрылся (Coddy завершился) — модуль завершается.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <stdio.h>

typedef void (*MRRegister)(dispatch_queue_t);
typedef void (*MRGetInfo)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetPlaying)(dispatch_queue_t, void (^)(BOOL));
typedef void (*MRGetPID)(dispatch_queue_t, void (^)(int));
typedef Boolean (*MRSend)(int, NSDictionary *);
typedef void (*MRSetElapsed)(double);

static MRGetInfo getInfo;
static MRGetPlaying getPlaying;
static MRGetPID getPID;
static MRSend sendCommand;
static MRSetElapsed setElapsed;  // перемотка; нет в системе — команда seek просто не работает
static NSString *artworkDir;
static NSString *lastLine;
static NSString *lastArtworkId;
static NSString *lastArtworkPath;
static BOOL emitScheduled;
static dispatch_queue_t queue;

static id key(NSDictionary *info, NSString *name) {
    return info[[@"kMRMediaRemoteNowPlayingInfo" stringByAppendingString:name]];
}

static NSString *safeName(NSString *s) {
    NSCharacterSet *bad = [[NSCharacterSet alphanumericCharacterSet] invertedSet];
    return [[s componentsSeparatedByCharactersInSet:bad] componentsJoinedByString:@""];
}

/// Обложка — файлом, только когда сменилась (старая удаляется).
static NSString *saveArtwork(NSDictionary *info) {
    NSData *data = key(info, @"ArtworkData");
    if (![data isKindOfClass:[NSData class]] || data.length == 0) return nil;
    NSString *ident = key(info, @"ArtworkIdentifier");
    if (![ident isKindOfClass:[NSString class]]) ident = [NSString stringWithFormat:@"%lu", (unsigned long)data.hash];
    if ([ident isEqualToString:lastArtworkId] && lastArtworkPath) return lastArtworkPath;
    NSString *path = [artworkDir stringByAppendingPathComponent:
                      [NSString stringWithFormat:@"artwork-%@.jpg", safeName(ident)]];
    if (![data writeToFile:path atomically:YES]) return nil;
    if (lastArtworkPath && ![lastArtworkPath isEqualToString:path]) {
        [[NSFileManager defaultManager] removeItemAtPath:lastArtworkPath error:nil];
    }
    lastArtworkId = ident;
    lastArtworkPath = path;
    return path;
}

static void put(NSMutableDictionary *out, NSString *name, id value, Class cls) {
    if ([value isKindOfClass:cls]) out[name] = value;
}

/// Снимок собирается из трёх ответов MediaRemote. Описание трека иногда приходит поздно или не приходит
/// (на паузе, сразу после запуска плеера) — тогда через 0,7 с отправляем то, что есть (pid и статус),
/// а опоздавшее описание досылаем отдельной строкой.
static void emit(void) {
    emitScheduled = NO;
    __block int pid = 0;
    __block BOOL playing = NO;
    __block NSDictionary *info = nil;
    __block int answers = 0;
    __block BOOL sent = NO;
    __block void (^build)(void) = nil;
    void (^finish)(BOOL) = ^(BOOL force) {
        if (sent || (!force && answers < 3)) return;
        sent = YES;
        build();
    };
    build = ^{
        NSMutableDictionary *out = [NSMutableDictionary dictionary];
        out[@"pid"] = @(pid);
        out[@"playing"] = @(playing);
        put(out, @"title", key(info, @"Title"), [NSString class]);
        put(out, @"artist", key(info, @"Artist"), [NSString class]);
        put(out, @"album", key(info, @"Album"), [NSString class]);
        put(out, @"duration", key(info, @"Duration"), [NSNumber class]);
        put(out, @"elapsed", key(info, @"ElapsedTime"), [NSNumber class]);
        put(out, @"rate", key(info, @"PlaybackRate"), [NSNumber class]);
        NSDate *ts = key(info, @"Timestamp");
        if ([ts isKindOfClass:[NSDate class]]) out[@"timestamp"] = @(ts.timeIntervalSince1970);
        if (!info) out[@"partial"] = @YES;
        NSString *art = info ? saveArtwork(info) : nil;
        if (art) out[@"artwork"] = art;
        NSData *json = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
        if (!json) return;
        NSString *line = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
        if ([line isEqualToString:lastLine]) return;
        lastLine = line;
        printf("%s\n", line.UTF8String);
        fflush(stdout);
    };
    dispatch_queue_t q = queue;
    getPID(q, ^(int p) { pid = p; answers++; finish(NO); });
    getPlaying(q, ^(BOOL b) { playing = b; answers++; finish(NO); });
    getInfo(q, ^(NSDictionary *d) {
        info = d;
        answers++;
        // Опоздало — снимок уже ушёл без описания: досылаем полный.
        if (sent && d.count > 0) build(); else finish(NO);
    });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), q, ^{ finish(YES); });
}

/// Несколько событий подряд (трек сменился: название, обложка, статус) — одна строка.
static void scheduleEmit(void) {
    if (emitScheduled) return;
    emitScheduled = YES;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 120 * NSEC_PER_MSEC), queue, ^{ emit(); });
}

static void handleCommand(NSString *cmd) {
    // MRMediaRemoteCommand: 0 play, 1 pause, 2 toggle, 4 next, 5 previous.
    NSDictionary *map = @{@"play": @0, @"pause": @1, @"toggle": @2, @"next": @4, @"previous": @5};
    NSNumber *code = map[cmd];
    if (code) sendCommand(code.intValue, nil);
    else if ([cmd isEqualToString:@"refresh"]) { lastLine = nil; scheduleEmit(); }
    else if ([cmd hasPrefix:@"seek "] && setElapsed) {
        double seconds = [cmd substringFromIndex:5].doubleValue;
        if (seconds >= 0 && isfinite(seconds)) setElapsed(seconds);
    }
}

static void setup(void) {
    @autoreleasepool {
        void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
        MRRegister reg = mr ? (MRRegister)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications") : NULL;
        getInfo = mr ? (MRGetInfo)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo") : NULL;
        getPlaying = mr ? (MRGetPlaying)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying") : NULL;
        getPID = mr ? (MRGetPID)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationPID") : NULL;
        sendCommand = mr ? (MRSend)dlsym(mr, "MRMediaRemoteSendCommand") : NULL;
        setElapsed = mr ? (MRSetElapsed)dlsym(mr, "MRMediaRemoteSetElapsedTime") : NULL;
        if (!reg || !getInfo || !getPlaying || !getPID || !sendCommand) {
            printf("{\"error\":\"mediaremote\"}\n");
            fflush(stdout);
            exit(2);
        }

        NSArray *args = [[NSProcessInfo processInfo] arguments];
        artworkDir = args.count >= 2 ? args.lastObject : NSTemporaryDirectory();
        NSFileManager *fm = [NSFileManager defaultManager];
        [fm createDirectoryAtPath:artworkDir withIntermediateDirectories:YES attributes:nil error:nil];
        // Обложки прошлых запусков больше не нужны.
        for (NSString *name in [fm contentsOfDirectoryAtPath:artworkDir error:nil]) {
            if ([name hasPrefix:@"artwork-"]) [fm removeItemAtPath:[artworkDir stringByAppendingPathComponent:name] error:nil];
        }

        reg(queue);
        NSNotificationCenter *nc = [NSNotificationCenter defaultCenter];
        for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification",
                                 @"kMRMediaRemoteNowPlayingApplicationClientStateDidChange"]) {
            [nc addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification *n) {
                dispatch_async(queue, ^{ scheduleEmit(); });
            }];
        }

        // Команды из stdin — в своём потоке; конец stdin (Coddy завершился) — выход.
        [NSThread detachNewThreadWithBlock:^{
            char buf[256];
            while (fgets(buf, sizeof buf, stdin)) {
                NSString *cmd = [[NSString stringWithUTF8String:buf]
                                 stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
                dispatch_async(queue, ^{ handleCommand(cmd); });
            }
            exit(0);
        }];

        scheduleEmit();
    }
}

__attribute__((constructor)) static void start(void) {
    queue = dispatch_queue_create("coddy.nowplaying", DISPATCH_QUEUE_SERIAL);
    // Только запускаем — работа начнётся, когда загрузчик отпустит блокировку.
    dispatch_async(queue, ^{ setup(); });
}
