import { ConnectFailure } from '../domain/device-state';

/**
 * 连接失败原因 → 文案（规格 6.3 原文）。
 * 页面不自己拼错误文案，统一走这里。
 */
export function connectFailureText(failure: number): Resource {
  if (failure === ConnectFailure.BLUETOOTH_OFF) {
    return $r('app.string.openBtTip');
  }
  if (failure === ConnectFailure.NOT_SUPPORTED) {
    return $r('app.string.bleNotSupported');
  }
  if (failure === ConnectFailure.PERMISSION_DENIED) {
    return $r('app.string.blePermissionDenied');
  }
  if (failure === ConnectFailure.NOT_FOUND) {
    return $r('app.string.noDeviceSearched');
  }
  if (failure === ConnectFailure.TIMEOUT) {
    return $r('app.string.deviceConnectionTimeout');
  }
  if (failure === ConnectFailure.TIMESTAMP_TIMEOUT) {
    // 规格 6.3：timestampTimeout → 等待设备确认时间戳超时
    return $r('app.string.deviceTimestampTimeout');
  }
  if (failure === ConnectFailure.DEVICE_DISCONNECTED) {
    return $r('app.string.deviceIsDisconnected');
  }
  if (failure === ConnectFailure.SERVICES_UNAVAILABLE) {
    return $r('app.string.bleServicesUnavailable');
  }
  if (failure === ConnectFailure.LINK_FAILED) {
    return $r('app.string.bleLinkFailed');
  }
  if (failure === ConnectFailure.INIT_FAILED) {
    return $r('app.string.bleInitFailed');
  }
  if (failure === ConnectFailure.NOTIFY_FAILED) {
    return $r('app.string.bleNotifyFailed');
  }
  if (failure === ConnectFailure.CANCELED) {
    return $r('app.string.bleConnectCanceled');
  }
  return $r('app.string.connectDeviceFailedRetry');
}
