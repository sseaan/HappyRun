import { BlurStrategy, ScrollEffectType } from '@kit.UIDesignKit';
import { MaterialPolicy } from './MaterialPolicy';

/**
 * HDS 沉浸标题栏参数（docs/design.md 第 5 节）。
 *
 * HDS 的 style 是部分生效的，`menu` 即使为空也要下发，否则可能残留上一页的动作。
 * 材质能力与总开关统一走 MaterialPolicy；材质关闭时同时关掉模糊，避免出现
 * “有材质层但内容看不清”的中间态。
 */
export function immersiveTitleBar(
  mainTitle: ResourceStr,
  actions: Record<string, Object>[] = []
): Record<string, Object> {
  const title: Record<string, Object> = { 'mainTitle': mainTitle };
  const menu: Record<string, Object> = {
    'value': actions,
    'maxCount': actions.length > 0 ? actions.length : 1
  };
  const content: Record<string, Object> = { 'title': title, 'menu': menu };
  const material: Record<string, Object> = {
    'materialType': MaterialPolicy.type(),
    'materialLevel': MaterialPolicy.level()
  };
  const scroll: Record<string, Object> = {
    'enableScrollEffect': MaterialPolicy.enabled(),
    'scrollEffectType': ScrollEffectType.GRADIENT_BLUR
  };
  const style: Record<string, Object> = {
    'blurStrategy': MaterialPolicy.enabled() ? BlurStrategy.ENABLE : BlurStrategy.DISABLE,
    'systemMaterialEffect': material,
    'scrollEffectOpts': scroll
  };
  return {
    'avoidLayoutSafeArea': true,
    'enableComponentSafeArea': false,
    'content': content,
    'style': style
  };
}

/** 标题栏右侧单个图标动作（最多两个）。 */
export function titleBarAction(
  label: ResourceStr,
  icon: Resource,
  action: () => void
): Record<string, Object> {
  const item: Record<string, Object> = {
    'label': label,
    'icon': icon,
    'isEnabled': true,
    'action': action
  };
  return { 'content': item };
}
