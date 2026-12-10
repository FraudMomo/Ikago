#import <AppKit/AppKit.h>

NS_ASSUME_NONNULL_BEGIN
/// What a screen-sharing site may share: the kind of macOS picker that opens (`None` denies).
typedef NS_ENUM(NSInteger, IKCEFScreenSource) { IKCEFScreenSourceNone, IKCEFScreenSourceScreen, IKCEFScreenSourceWindow };
NS_SWIFT_UI_ACTOR
@interface IKCEFMediaRequest : NSObject
@property(nonatomic, readonly) NSString *origin;
@property(nonatomic, readonly) BOOL camera;
@property(nonatomic, readonly) BOOL microphone;
/// A `getDisplayMedia` request (desktop video, optionally with desktop audio). Answer it with `resolveScreen:`;
/// `resolve:YES` on one denies.
@property(nonatomic, readonly) BOOL screen;
@property(nonatomic, readonly) BOOL systemAudio;
@property(nonatomic, readonly) BOOL resolved;
@property(nonatomic, copy, nullable) void (^cancellationHandler)(void);
- (void)resolve:(BOOL)allow;
- (void)resolveScreen:(IKCEFScreenSource)source;
/// The permission bits an answer to a screen request hands to Chromium: desktop video, the window-picker bit for a
/// window, and desktop audio when the site asked for it and `audio` is set. 0 for `None`.
+ (uint32_t)screenPermissionsForSource:(IKCEFScreenSource)source audio:(BOOL)audio;
@end
/// A site's permission prompt from Chromium (location, clipboard, MIDI and the rest): the CEF permission bits it asks
/// for. Fail-closed: resolved once; dropped unresolved, it denies.
NS_SWIFT_UI_ACTOR
@interface IKCEFPermissionPrompt : NSObject
@property(nonatomic, readonly) NSString *origin;
/// `cef_permission_request_types_t` bits.
@property(nonatomic, readonly) uint32_t permissions;
@property(nonatomic, readonly) BOOL resolved;
/// Chromium took the prompt away itself (the page navigated, the request ended).
@property(nonatomic, copy, nullable) void (^cancellationHandler)(void);
- (void)resolve:(BOOL)allow;
@end
/// Embedded, native-view CEF page. All methods and callbacks use the main thread.
NS_SWIFT_UI_ACTOR
@interface IKCEFPage : NSView
@property(nonatomic, copy, nullable) void (^eventHandler)(NSString *, NSDictionary *);
@property(nonatomic, copy, nullable) void (^externalLinkHandler)(NSURL *, NSString *);
@property(nonatomic, copy, nullable) BOOL (^popupHandler)(IKCEFPage *, NSString *, BOOL);
@property(nonatomic, copy, nullable) BOOL (^navigationHandler)(NSURL *, NSString *method);
/// A clicked link Peek may take: trigger 0 Shift-click, 1 a link that opens a new tab, 2 a plain link. YES: peeked.
@property(nonatomic, copy, nullable) BOOL (^peekHandler)(NSURL *, NSInteger trigger);
/// A link the person asked to open in a new tab (⌘-click, middle-click): the URL and whether it stays in the background.
@property(nonatomic, copy, nullable) void (^newTabHandler)(NSURL *, BOOL background);
@property(nonatomic, copy, nullable) void (^mediaPermissionHandler)(IKCEFMediaRequest *);
@property(nonatomic, copy, nullable) void (^permissionPromptHandler)(IKCEFPermissionPrompt *);
/// Asked before a download starts: page URL, file URL, and a reply. No reply means no download.
@property(nonatomic, copy, nullable) void (^downloadGateHandler)(NSString *, NSString *, void (^)(BOOL));
/// A site or proxy asks for a name and password: host, port, realm, whether it's a proxy, whether the password
/// travels encrypted, and refused tries so far. Call the reply once: a name and password to sign in, nils to cancel.
/// Without a handler every request is cancelled; Chromium's own sign-in window never shows.
@property(nonatomic, copy, nullable) void (^signInHandler)(NSString *host, NSInteger port, NSString *realm, BOOL proxy,
    BOOL secure, NSInteger failures, void (^reply)(NSString *_Nullable user, NSString *_Nullable password));
/// Receives the hidden DevTools window once it exists, and nil when it closes.
@property(nonatomic, copy, nullable) void (^devToolsWindowHandler)(NSWindow *_Nullable);
@property(nonatomic, readonly) BOOL ready;
@property(nonatomic) int rendererProcessID;
@property(nonatomic, readonly, getter=isClosed) BOOL closed;
@property(nonatomic, readonly) BOOL canGoBack;
@property(nonatomic, readonly) BOOL canGoForward;
@property(nonatomic, readonly) BOOL loading;
@property(nonatomic) BOOL audioMuted;
@property(nonatomic) double zoomLevel;
@property(nonatomic) CGFloat topInset;
/// Room kept free along the page's edges inside this view, for docked DevTools: Chromium's view fills the rest.
@property(nonatomic) NSEdgeInsets contentInsets;
/// Where Chromium's view is, in this view's coordinates: the bounds less `topInset` and `contentInsets`.
@property(nonatomic, readonly) NSRect contentFrame;
/// Runs in every layout of this view, before Chromium's view is placed (it may set `contentInsets` then), and when the
/// view moves to another window or superview or is hidden or shown, so what is placed beside the page (docked DevTools)
/// moves in the same pass, live resizes included.
@property(nonatomic, copy, nullable) void (^geometryHandler)(void);
/// Runs in the main world of every new document before the page's own scripts. Set before the page attaches.
@property(nonatomic, copy, nullable) NSString *documentStartScript;
- (instancetype)initWithFrame:(NSRect)frame NS_UNAVAILABLE;
- (nullable instancetype)initWithCoder:(NSCoder *)coder NS_UNAVAILABLE;
/// Fails unless the named context is already prepared. Never falls back to default.
+ (nullable instancetype)pageWithProfile:(NSString *)profile error:(NSError **)error NS_SWIFT_NAME(make(profile:));
- (void)loadURL:(NSString *)url;
- (void)goBack;
- (void)goForward;
- (void)reloadIgnoringCache:(BOOL)ignoreCache;
- (void)stopLoading;
- (void)focusPage;
- (void)findText:(NSString *)text forward:(BOOL)forward matchCase:(BOOL)matchCase;
- (void)clearFind;
/// The main frame's source as Chromium received it (View Source); nil when the page isn't ready. Runs on the main thread.
- (void)sourceWithCompletion:(void (^)(NSString *_Nullable source))completion NS_SWIFT_NAME(source(completion:));
/// Writes the whole page as a paginated PDF to `path` (Chromium's own print): paper of `paper` inches in portrait (swapped
/// when `landscape`), `margin` inches all round, the page laid out at `scale` (1 is the paper's width), with or without
/// backgrounds. `completion` runs on the main thread; NO when the page isn't ready, the numbers are out of range, or
/// Chromium couldn't write the file.
- (void)savePDFToPath:(NSString *)path landscape:(BOOL)landscape paperInches:(CGSize)paper marginInches:(double)margin
               scale:(double)scale backgrounds:(BOOL)backgrounds completion:(void (^)(BOOL ok))completion
    NS_SWIFT_NAME(savePDF(to:landscape:paperInches:marginInches:scale:backgrounds:completion:));
/// The page as one PDF page of `inches` (the document's size), with no margins: Save Page's Long PDF.
- (void)saveLongPDFToPath:(NSString *)path inches:(CGSize)inches completion:(void (^)(BOOL ok))completion
    NS_SWIFT_NAME(saveLongPDF(to:inches:completion:));
/// Leaves element fullscreen, as if the page had asked (Escape, or the window left full screen).
- (void)exitFullscreen;
/// Fits the page to its view again after a big, animated size change (full screen): Chromium can keep drawing the
/// size it saw mid-change, cutting off the top, until its view's size changes once more.
- (void)refitPage;
/// Ends all streams by reloading, blocking further capture until explicit navigation/reload.
- (void)stopCaptureAndReload;
/// Cancels all requests on navigation, process death and close.
- (void)closePage;
@end
@interface IKCEFPage (DeveloperTools)
@property(nonatomic, readonly) BOOL devToolsVisible;
- (void)setDeveloperToolsEnabled:(BOOL)enabled;
- (void)toggleDevTools;
- (void)inspectAtPoint:(NSPoint)point;
@end
@interface IKCEFPage (DevTools)
/// Raw CDP stays at the browser boundary; Swift builds isolated-world operations.
- (void)devToolsMethod:(NSString *)method parameters:(NSDictionary *)parameters
           completion:(void (^)(NSDictionary *_Nullable, NSError *_Nullable))completion;
@end
NS_ASSUME_NONNULL_END
