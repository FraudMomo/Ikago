#import "IKCEFPageInternal.h"

// Pairs with CEF/patches/screen-share-picker.patch (kIkagoWindowPickerBit in cef/libcef/browser/media_access_query.cc):
// with desktop video allowed, CEF opens macOS's content sharing picker, for a window when this bit is also set and for
// a display otherwise. The bit is outside cef_media_access_permission_types_t.
static const uint32_t IKCEFWindowPickerBit = 1u << 30;

@implementation IKCEFMediaRequest {
  CefRefPtr<CefMediaAccessCallback> _callback;
  uint32_t _permissions;
}
- (instancetype)initWithOrigin:(NSString *)origin permissions:(uint32_t)permissions
                     callback:(CefRefPtr<CefMediaAccessCallback>)callback {
  if ((self = [super init])) { _origin = [origin copy]; _permissions = permissions; _callback = callback; }
  return self;
}
- (BOOL)camera { return (_permissions & CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE) != 0; }
- (BOOL)microphone { return (_permissions & CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE) != 0; }
- (BOOL)screen { return (_permissions & CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE) != 0; }
- (BOOL)systemAudio { return (_permissions & CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE) != 0; }
- (BOOL)resolved { return !_callback; }
- (void)resolve:(BOOL)allow {
  // A screen request is only ever allowed through `resolveScreen:`, which names what the picker offers.
  [self finish:(allow && !self.screen) ? _permissions : 0];
}
- (void)resolveScreen:(IKCEFScreenSource)source {
  [self finish:self.screen ? [IKCEFMediaRequest screenPermissionsForSource:source audio:self.systemAudio] : 0];
}
+ (uint32_t)screenPermissionsForSource:(IKCEFScreenSource)source audio:(BOOL)audio {
  if (source == IKCEFScreenSourceNone) return 0;
  uint32_t permissions = CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE;
  if (audio) permissions |= CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE;
  if (source == IKCEFScreenSourceWindow) permissions |= IKCEFWindowPickerBit;
  return permissions;
}
// 0 denies.
- (void)finish:(uint32_t)permissions {
  NSParameterAssert(NSThread.isMainThread);
  auto callback = _callback;
  _callback = nullptr;
  self.cancellationHandler = nil;
  if (!callback) return;
  if (permissions) callback->Continue(permissions); else callback->Cancel();
}
- (void)cancel {
  auto handler = self.cancellationHandler;
  [self resolve:NO];
  if (handler) handler();
}
- (void)dealloc { if (_callback) _callback->Cancel(); }
@end

@implementation IKCEFPermissionPrompt {
  CefRefPtr<CefPermissionPromptCallback> _callback;
  uint64_t _promptID;
}
- (uint64_t)promptID { return _promptID; }
- (instancetype)initWithOrigin:(NSString *)origin promptID:(uint64_t)promptID permissions:(uint32_t)permissions
                      callback:(CefRefPtr<CefPermissionPromptCallback>)callback {
  if ((self = [super init])) { _origin = [origin copy]; _promptID = promptID; _permissions = permissions; _callback = callback; }
  return self;
}
- (BOOL)resolved { return !_callback; }
- (void)resolve:(BOOL)allow {
  NSParameterAssert(NSThread.isMainThread);
  auto callback = _callback;
  _callback = nullptr;
  self.cancellationHandler = nil;
  if (callback) callback->Continue(allow ? CEF_PERMISSION_RESULT_ACCEPT : CEF_PERMISSION_RESULT_DENY);
}
- (void)cancel {
  auto handler = self.cancellationHandler;
  [self resolve:NO];
  if (handler) handler();
}
- (void)abandon {
  _callback = nullptr;
  auto handler = self.cancellationHandler;
  self.cancellationHandler = nil;
  if (handler) handler();
}
- (void)dealloc { if (_callback) _callback->Continue(CEF_PERMISSION_RESULT_DENY); }
@end
