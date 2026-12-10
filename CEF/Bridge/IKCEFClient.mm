#import "IKCEFPageInternal.h"
#import "IKCEFRuntimeInternal.h"
#include "include/cef_parser.h"
#include "include/cef_navigation_entry.h"
#include "include/cef_ssl_status.h"
#include "include/cef_ssl_info.h"
#include <map>
#include <string>

NSString *IKCEFString(const CefString& value) {
  return [NSString stringWithUTF8String:value.ToString().c_str()] ?: @"";
}
NSError *IKCEFError(NSString *message) {
  return [NSError errorWithDomain:@"Ikago.CEF" code:1
      userInfo:@{NSLocalizedDescriptionKey: message}];
}

namespace {
class Client final : public CefClient, public CefLifeSpanHandler,
    public CefDisplayHandler, public CefLoadHandler, public CefRequestHandler,
    public CefPermissionHandler, public CefFindHandler, public CefDownloadHandler,
    public CefKeyboardHandler, public CefDevToolsMessageObserver {
 public:
  explicit Client(IKCEFPage *page) : page_(page), dialogs_(IKCEFMakeDialogs(page)) {}
  Client(IKCEFPage *page, IKCEFPage *opener, int popup) : page_(page), opener_(opener), popup_(popup), dialogs_(IKCEFMakeDialogs(page)) {}
  CefRefPtr<CefJSDialogHandler> GetJSDialogHandler() override { return dialogs_; }
  CefRefPtr<CefContextMenuHandler> GetContextMenuHandler() override { return IKCEFMakeContextMenu(page_); }
  CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
  CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
  CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
  CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
  CefRefPtr<CefPermissionHandler> GetPermissionHandler() override { return this; }
  CefRefPtr<CefFindHandler> GetFindHandler() override { return this; }
  CefRefPtr<CefKeyboardHandler> GetKeyboardHandler() override { return this; }
  bool OnProcessMessageReceived(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame,
      CefProcessId source, CefRefPtr<CefProcessMessage> message) override {
    if (source != PID_RENDERER || !frame->IsMain() || message->GetName() != "ikago.rendererPID") return false;
    int pid = message->GetArgumentList()->GetInt(0);
    if (pid > 0) page_.rendererProcessID = pid;
    return true;
  }
  CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
  bool OnBeforeDownload(CefRefPtr<CefBrowser> browser, CefRefPtr<CefDownloadItem> item,
      const CefString& name, CefRefPtr<CefBeforeDownloadCallback> callback) override {
    IKCEFPage *page = page_;
    NSString *url = [NSString stringWithUTF8String:item->GetOriginalUrl().ToString().c_str()];
    BOOL requested = page && page->_requestedDownload && [page->_requestedDownload isEqualToString:url];
    if (requested) page->_requestedDownload = nil;
    if (requested) return IKCEFBeforeDownload(browser, item, name, callback, nil);
    return IKCEFBeforeDownload(browser, item, name, callback, page.downloadGateHandler);
  }
  void OnDownloadUpdated(CefRefPtr<CefBrowser> browser, CefRefPtr<CefDownloadItem> item,
      CefRefPtr<CefDownloadItemCallback> callback) override { IKCEFDownloadUpdated(browser, item, callback); }
  void OnAfterCreated(CefRefPtr<CefBrowser> browser) override {
    IKCEFPage *page = page_;
    if (!page) { browser->GetHost()->CloseBrowser(true); return; }
    page->_client = this;
    page->_registration = browser->GetHost()->AddDevToolsMessageObserver(this);
    [page attached:browser];
    IKCEFPage *opener = opener_;
    if (opener) [opener->_pendingPopups removeObjectForKey:@(popup_)];
  }
  bool DoClose(CefRefPtr<CefBrowser> browser) override {
    // This browser is a tab, not the top-level SwiftUI window. Destroy its
    // native child view instead of forwarding performClose: to that window.
    NSView *child = (__bridge NSView *)browser->GetHost()->GetWindowHandle();
    [child removeFromSuperview];
    return true;
  }
  void OnBeforeClose(CefRefPtr<CefBrowser>) override {
    IKCEFTrackBrowser(-1);
    IKCEFPage *page = page_;
    if (!page) return;
    page.rendererProcessID = 0;
    [page invalidateRequests:@"The page has closed."];
    page->_registration = nullptr;
    page->_browser = nullptr;
    page->_client = nullptr;
    page->_closing = YES;
    [page emit:@"closed" payload:@{}];
    [page browserClosed];
  }
  bool OnBeforePopup(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, int popup,
      const CefString& url, const CefString&, WindowOpenDisposition disposition, bool gesture,
      const CefPopupFeatures&, CefWindowInfo& window, CefRefPtr<CefClient>& client,
      CefBrowserSettings&, CefRefPtr<CefDictionaryValue>&, bool*) override {
    // Peek decides first (the person's setting): Shift-click, or a link that would open a new tab.
    if (gesture) {
      IKCEFPage *page = page_;
      const BOOL shift = (NSEvent.modifierFlags & NSEventModifierFlagShift) && !(NSEvent.modifierFlags & NSEventModifierFlagCommand);
      const NSInteger trigger = (disposition == CEF_WOD_NEW_WINDOW && shift) ? 0 : (disposition == CEF_WOD_NEW_FOREGROUND_TAB && !shift) ? 1 : -1;
      NSURL *target = [NSURL URLWithString:IKCEFString(url)];
      if (trigger >= 0 && page && !page.isClosed && page.peekHandler && target && page.peekHandler(target, trigger)) return true;
    }

    IKCEFPage *opener = page_;
    if (!gesture || !opener.popupHandler || opener.isClosed) return true;
    IKCEFPage *child = [[IKCEFPage alloc] initContainer];
    if (!opener.popupHandler(child, IKCEFString(url), disposition == CEF_WOD_NEW_BACKGROUND_TAB)) return true;
    client = new Client(child, opener, popup);
    child->_client = client;
    window.SetAsChild((__bridge CefWindowHandle)child, CefRect(0, 0, 800, 600));
    window.runtime_style = CEF_RUNTIME_STYLE_ALLOY;
    opener->_pendingPopups[@(popup)] = child;
    [child holdUntilSettled];  // the opener (and its _pendingPopups) may be gone before Chromium attaches the popup
    IKCEFTrackBrowser(1);
    return false;
  }
  void OnBeforePopupAborted(CefRefPtr<CefBrowser>, int popup) override {
    IKCEFPage *opener = page_;
    IKCEFPage *child = opener ? opener->_pendingPopups[@(popup)] : nil;
    if (!child) return;
    [opener->_pendingPopups removeObjectForKey:@(popup)];
    IKCEFTrackBrowser(-1);
    [child closePage];
    [child emit:@"closed" payload:@{}];
    [child browserClosed];  // no browser will ever attach
  }
  // A page entered or left element fullscreen (a video's fullscreen button); Ikago gives it the screen.
  void OnFullscreenModeChange(CefRefPtr<CefBrowser>, bool fullscreen) override {
    fullscreen_ = fullscreen;
    [page_ emit:@"fullscreen" payload:@{@"value": @(fullscreen)}];
  }
  // Esc in element fullscreen leaves that and nothing else. Alloy pages don't do it themselves, and an Esc left
  // unhandled would reach the window, which leaves its own full screen for it. Consuming the key keeps it from the
  // page and the window (the window's cancel is its key-down action).
  bool OnPreKeyEvent(CefRefPtr<CefBrowser> browser, const CefKeyEvent& event, CefEventHandle,
      bool*) override {
    if (!fullscreen_ || event.windows_key_code != 27) return false;
    if (event.type == KEYEVENT_RAWKEYDOWN) browser->GetHost()->ExitFullscreen(true);
    return true;
  }
  // The address of the link under the pointer (empty when it leaves), for the status bar.
  void OnStatusMessage(CefRefPtr<CefBrowser>, const CefString& value) override {
    [page_ emit:@"status" payload:@{@"value": IKCEFString(value)}];
  }
  void OnTitleChange(CefRefPtr<CefBrowser>, const CefString& title) override {
    [page_ emit:@"title" payload:@{@"value": IKCEFString(title)}];
  }
  void OnAddressChange(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame,
      const CefString& url) override {
    if (frame->IsMain()) [page_ emit:@"url" payload:@{@"value": DisplayedURL(browser, url)}];
  }
  /// A source view's frame has the page's own address; the tab shows the view-source: address it was opened at.
  static NSString *DisplayedURL(CefRefPtr<CefBrowser> browser, const CefString& url) {
    CefRefPtr<CefNavigationEntry> entry = browser->GetHost()->GetVisibleNavigationEntry();
    NSString *display = entry ? IKCEFString(entry->GetDisplayURL()) : nil;
    return [display.lowercaseString hasPrefix:@"view-source:"] ? display : IKCEFString(url);
  }
  void OnFaviconURLChange(CefRefPtr<CefBrowser>, const std::vector<CefString>& urls) override {
    if (!urls.empty()) [page_ emit:@"favicon" payload:@{@"value": IKCEFString(urls.front())}];
  }
  void OnLoadingProgressChange(CefRefPtr<CefBrowser>, double progress) override {
    [page_ emit:@"progress" payload:@{@"value": @(progress)}];
  }
  void OnLoadingStateChange(CefRefPtr<CefBrowser>, bool loading, bool back, bool forward) override {
    [page_ emit:@"loading" payload:@{@"value": @(loading), @"back": @(back), @"forward": @(forward)}];
  }
  void OnLoadStart(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, TransitionType) override {
    if (!frame->IsMain()) return;
    [page_ invalidateRequests:@"The page navigated."];
    [page_ emit:@"commit" payload:@{@"value": DisplayedURL(browser, frame->GetURL())}];
  }
  // Called on the IO thread. Always answered here (true), so Chromium never shows its own sign-in window: Ikago's
  // prompt answers, or the request is cancelled.
  bool GetAuthCredentials(CefRefPtr<CefBrowser>, const CefString& origin, bool proxy, const CefString& host, int port,
      const CefString& realm, const CefString& scheme, CefRefPtr<CefAuthCallback> callback) override {
    NSString *hostName = IKCEFString(host), *realmName = IKCEFString(realm), *schemeName = IKCEFString(scheme).lowercaseString;
    NSString *originScheme = [NSURL URLWithString:IKCEFString(origin)].scheme.lowercaseString ?: @"";
    BOOL secure = (!proxy && [originScheme isEqualToString:@"https"]) || ![schemeName isEqualToString:@"basic"];
    CefRefPtr<Client> retained = this;
    dispatch_async(dispatch_get_main_queue(), ^{
      IKCEFPage *page = retained->page_;
      auto handler = page.signInHandler;
      if (!page || page.isClosed || !handler) { callback->Cancel(); return; }
      std::string key = std::string(proxy ? "proxy:" : "") + hostName.UTF8String + ":" + std::to_string(port) + ":" + realmName.UTF8String;
      int failures = retained->signInTries_[key]++;
      __block bool answered = false;
      handler(hostName, port, realmName, proxy, secure, failures, ^(NSString *user, NSString *password) {
        if (answered) return;
        answered = true;
        if (user && password) callback->Continue(user.UTF8String, password.UTF8String);
        else { retained->signInTries_.erase(key); callback->Cancel(); }
      });
    });
    return true;
  }
  void OnLoadError(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, ErrorCode code,
      const CefString&, const CefString& url) override {
    if (frame->IsMain() && code != ERR_ABORTED)
      [page_ emit:@"failure" payload:@{@"code": @(code), @"url": IKCEFString(url)}];
  }
  void OnLoadEnd(CefRefPtr<CefBrowser> browser, CefRefPtr<CefFrame> frame, int) override {
    [page_ emit:@"document" payload:@{}];
    if (!frame->IsMain()) return;
    signInTries_.clear();
    auto entry = browser->GetHost()->GetVisibleNavigationEntry();
    auto ssl = entry ? entry->GetSSLStatus() : nullptr;
    bool secure = ssl && ssl->IsSecureConnection() && !CefIsCertStatusError(ssl->GetCertStatus()) &&
        ssl->GetContentStatus() == SSL_CONTENT_NORMAL_CONTENT;
    [page_ emit:@"security" payload:@{@"value": @(secure)}];
  }
  // ⌘-click and middle-click arrive here, not in OnBeforePopup. Unhandled, CEF would open the link in this tab.
  bool OnOpenURLFromTab(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString& target,
      WindowOpenDisposition disposition, bool gesture) override {
    bool newTab = disposition == CEF_WOD_NEW_BACKGROUND_TAB || disposition == CEF_WOD_NEW_FOREGROUND_TAB ||
        disposition == CEF_WOD_NEW_WINDOW;
    IKCEFPage *page = page_;
    NSURL *url = [NSURL URLWithString:IKCEFString(target)];
    NSString *scheme = url.scheme.lowercaseString;
    if (!newTab || !gesture || !page || page.isClosed || !page.newTabHandler ||
        !([scheme isEqual:@"http"] || [scheme isEqual:@"https"])) return false;
    if (disposition == CEF_WOD_NEW_WINDOW && (NSEvent.modifierFlags & NSEventModifierFlagShift)) {
      [page emit:@"contextAction" payload:@{@"action": @"peek", @"text": IKCEFString(target)}];
      return true;
    }
    BOOL background = disposition == CEF_WOD_NEW_BACKGROUND_TAB;
    dispatch_async(dispatch_get_main_queue(), ^{
      if (!page.isClosed && page.newTabHandler) page.newTabHandler(url, background);
    });
    return true;
  }
  bool OnBeforeBrowse(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame,
      CefRefPtr<CefRequest> request, bool gesture, bool redirect) override {
    if (frame->IsMain()) {
      [page_ invalidateRequests:@"The page is navigating."];
      [page_ emit:@"navigation" payload:@{}];
    }
    NSURL *url = [NSURL URLWithString:IKCEFString(request->GetURL())];
    NSString *scheme = url.scheme.lowercaseString;
    IKCEFPage *owner = page_;
    if (!owner || owner.isClosed) return true;
    if ([scheme isEqual:@"file"])
      return !frame->IsMain() || ![url.URLByStandardizingPath.path isEqual:owner->_approvedFilePath];
    if (frame->IsMain() && ![scheme isEqual:@"about"]) owner->_approvedFilePath = nil;
    // A plain link click Peek takes (Automatic Peek from a pinned tab or search results).
    if (frame->IsMain() && gesture && !redirect && owner.peekHandler && url
        && (request->GetTransitionType() & TT_SOURCE_MASK) == TT_LINK
        && !(NSEvent.modifierFlags & (NSEventModifierFlagShift | NSEventModifierFlagCommand))
        && owner.peekHandler(url, 2)) return true;
    if (frame->IsMain() && owner.navigationHandler && !owner.navigationHandler(url, IKCEFString(request->GetMethod()))) return true;
    if ([scheme isEqual:@"http"] || [scheme isEqual:@"https"] ||
        [scheme isEqual:@"about"] || [scheme isEqual:@"chrome-extension"]) return false;
    // Local files, javascript/data and browser privileged schemes are never
    // external app launches. Preserve the complete callback URL only in memory.
    NSSet *blocked = [NSSet setWithArray:@[@"file", @"javascript", @"data", @"chrome", @"devtools", @"ikago"]];
    IKCEFPage *page = page_;
    if (url && frame->IsMain() && ![blocked containsObject:scheme] && page.externalLinkHandler) {
      NSString *host = [NSURL URLWithString:IKCEFString(frame->GetURL())].host ?: @"";
      dispatch_async(dispatch_get_main_queue(), ^{
        if (!page.isClosed && page.externalLinkHandler) page.externalLinkHandler(url, host);
      });
    }
    return true;
  }
  void OnRenderProcessTerminated(CefRefPtr<CefBrowser>, TerminationStatus, int,
      const CefString&) override {
    page_.rendererProcessID = 0;
    [page_ invalidateRequests:@"The renderer stopped."];
    [page_ emit:@"crash" payload:@{}];
  }
  bool OnRequestMediaAccessPermission(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame,
      const CefString& origin, uint32_t permissions, CefRefPtr<CefMediaAccessCallback> callback) override {
    IKCEFPage *page = page_;
    constexpr uint32_t devices = CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE | CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE;
    constexpr uint32_t screen = CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE | CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE;
    // Cross-origin subframes are denied. Camera and microphone, or a screen share (desktop video, with desktop audio
    // only alongside it, and only from the top frame), go to Ikago's prompt; a mix of devices and desktop is denied.
    // CEF still checks secure contexts, Permissions Policy and macOS device authorization.
    BOOL deviceRequest = permissions && !(permissions & ~devices);
    BOOL screenRequest = (permissions & CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE) && !(permissions & ~screen) &&
        frame && frame->IsMain();
    NSURL *requestURL = [NSURL URLWithString:IKCEFString(origin)];
    NSURL *top = page && page->_browser ? [NSURL URLWithString:IKCEFString(page->_browser->GetMainFrame()->GetURL())] : nil;
    NSNumber *requestPort = requestURL.port ?: ([requestURL.scheme isEqual:@"https"] ? @443 : @80);
    NSNumber *topPort = top.port ?: ([top.scheme isEqual:@"https"] ? @443 : @80);
    BOOL sameOrigin = top && [requestURL.scheme isEqual:top.scheme] &&
        [requestURL.host isEqual:top.host] && [requestPort isEqual:topPort];
    if (!page || page.isClosed || page->_captureBlocked || !page.mediaPermissionHandler ||
        !frame || !sameOrigin || !(deviceRequest || screenRequest)) { callback->Cancel(); return true; }
    IKCEFMediaRequest *request = [[IKCEFMediaRequest alloc] initWithOrigin:IKCEFString(origin) permissions:permissions callback:callback];
    for (IKCEFMediaRequest *old in [page->_mediaRequests copy])
      if (old.resolved) [page->_mediaRequests removeObject:old];
    [page->_mediaRequests addObject:request];
    page.mediaPermissionHandler(request);
    return true;
  }
  void OnMediaAccessChange(CefRefPtr<CefBrowser>, bool video, bool audio) override {
    [page_ emit:@"capture" payload:@{@"camera": @(video), @"microphone": @(audio)}];
  }
  // Every other permission a site asks for goes to Ikago's prompt (`PermissionRequest`), from the top frame's own
  // origin only; anything else, or a page with no handler, is denied.
  bool OnShowPermissionPrompt(CefRefPtr<CefBrowser> browser, uint64_t promptID, const CefString& origin,
      uint32_t permissions, CefRefPtr<CefPermissionPromptCallback> callback) override {
    IKCEFPage *page = page_;
    NSURL *requestURL = [NSURL URLWithString:IKCEFString(origin)];
    NSURL *top = browser ? [NSURL URLWithString:IKCEFString(browser->GetMainFrame()->GetURL())] : nil;
    BOOL sameSite = top && requestURL && [requestURL.scheme isEqual:top.scheme] && [requestURL.host isEqual:top.host];
    if (!page || page.isClosed || !page.permissionPromptHandler || !permissions || !sameSite) {
      callback->Continue(CEF_PERMISSION_RESULT_DENY);
      return true;
    }
    IKCEFPermissionPrompt *prompt = [[IKCEFPermissionPrompt alloc] initWithOrigin:IKCEFString(origin) promptID:promptID
                                                                      permissions:permissions callback:callback];
    for (IKCEFPermissionPrompt *old in [page->_permissionPrompts copy])
      if (old.resolved) [page->_permissionPrompts removeObject:old];
    [page->_permissionPrompts addObject:prompt];
    page.permissionPromptHandler(prompt);
    return true;
  }
  void OnDismissPermissionPrompt(CefRefPtr<CefBrowser>, uint64_t promptID, cef_permission_request_result_t) override {
    IKCEFPage *page = page_;
    if (!page) return;
    for (IKCEFPermissionPrompt *prompt in [page->_permissionPrompts copy]) {
      if (prompt.promptID != promptID) continue;
      [page->_permissionPrompts removeObject:prompt];
      [prompt abandon];
    }
  }
  // Chromium reports the selected match in an interim update and the count in the final one (which can leave the
  // selection out), so both kinds are passed on: the count only when it is final.
  void OnFindResult(CefRefPtr<CefBrowser>, int, int count, const CefRect&, int active, bool final) override {
    if (final) [page_ emit:@"find" payload:@{@"found": @(count > 0), @"count": @(count), @"active": @(active)}];
    else if (active > 0) [page_ emit:@"find" payload:@{@"found": @YES, @"active": @(active)}];
  }
  void OnDevToolsMethodResult(CefRefPtr<CefBrowser>, int identifier, bool success,
      const void *result, size_t size) override {
    [page_ methodResult:identifier success:success data:[NSData dataWithBytes:result length:size]];
  }
  void OnDevToolsEvent(CefRefPtr<CefBrowser>, const CefString& method, const void *params, size_t size) override {
    if (method == "Page.frameDetached") { [page_ emit:@"document" payload:@{}]; return; }
    // Only the browser's isolated-world binding is accepted; never enable Runtime or subscribe to page console logs.
    if (method != "Runtime.bindingCalled" || !params || size > 65536) return;
    id payload = [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:params length:size] options:0 error:nil];
    if ([payload isKindOfClass:NSDictionary.class] && [payload[@"name"] isEqual:@"__ikagoStateChanged"])
      [page_ emit:@"pageState" payload:payload];
  }
  void OnDevToolsAgentDetached(CefRefPtr<CefBrowser>) override {
    [page_ invalidateRequests:@"The renderer connection closed."];
  }
 private:
  CefRefPtr<CefJSDialogHandler> dialogs_;
  std::map<std::string, int> signInTries_;  // refused sign-ins per host and realm, main thread only
  __weak IKCEFPage *page_;
  __weak IKCEFPage *opener_;
  int popup_ = 0;
  bool fullscreen_ = false;  // the UI thread's, like every callback here
  IMPLEMENT_REFCOUNTING(Client);
};
}
CefRefPtr<CefClient> IKCEFMakeClient(IKCEFPage *page) { return new Client(page); }
