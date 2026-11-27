/**
 * Bridge to the BuoyCast iPhone/iPad app (ios/), which shows this dashboard
 * in a WKWebView and registers a "buoycast" script message handler.
 */

type NativeHandler = { postMessage: (message: { action: string }) => void };

function handler(): NativeHandler | undefined {
  const w = window as unknown as {
    webkit?: { messageHandlers?: { buoycast?: NativeHandler } };
  };
  return w.webkit?.messageHandlers?.buoycast;
}

/** True when running inside the BuoyCast app. */
export function inNativeApp(): boolean {
  return handler() !== undefined;
}

/** Open the app's own settings (Apple Health, Watch / AirPods, rower address). */
export function openNativeSettings(): void {
  handler()?.postMessage({ action: "openSettings" });
}
