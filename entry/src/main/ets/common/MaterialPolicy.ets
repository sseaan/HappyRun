import { deviceInfo } from '@kit.BasicServicesKit';
import { uiMaterial } from '@kit.ArkUI';
import { hdsMaterial } from '@kit.UIDesignKit';

/**
 * 沉浸光感统一入口（docs/design.md 第 3 节）。
 *
 * 页面与组件不允许各自判断材质能力：
 * - `supported()` 只问设备是否支持 IMMERSIVE；
 * - `enabled()` 是走查/演示用的总开关（关掉后所有组件必须回落到卡片底色）；
 * - `type()` / `level()` 直接喂给 HDS 标题栏与 uiMaterial。
 */
export class MaterialPolicy {
  static readonly KEY_ENABLED: string = 'materialEnabled';
  private static supportedCache: boolean | null = null;

  /** 设备是否支持 IMMERSIVE 材质（可能抛错，按不支持处理）。 */
  static supported(): boolean {
    if (MaterialPolicy.supportedCache !== null) {
      return MaterialPolicy.supportedCache;
    }
    let supported: boolean = false;
    try {
      const types: hdsMaterial.MaterialType[] = hdsMaterial.getSystemMaterialTypes();
      for (let index = 0; index < types.length; index++) {
        if (types[index] === hdsMaterial.MaterialType.IMMERSIVE) {
          supported = true;
          break;
        }
      }
    } catch (error) {
      supported = false;
    }
    MaterialPolicy.supportedCache = supported;
    return supported;
  }

  /** 材质总开关，默认开启；关闭后全站走兜底样式。 */
  static enabled(): boolean {
    const value: boolean | undefined = AppStorage.get<boolean>(MaterialPolicy.KEY_ENABLED);
    return value === undefined ? true : value;
  }

  static setEnabled(value: boolean): void {
    AppStorage.setOrCreate(MaterialPolicy.KEY_ENABLED, value);
  }

  /** 真正可以用材质的条件：开关打开且设备支持。 */
  static immersive(): boolean {
    return MaterialPolicy.enabled() && MaterialPolicy.supported();
  }

  static type(): hdsMaterial.MaterialType {
    return MaterialPolicy.immersive()
      ? hdsMaterial.MaterialType.IMMERSIVE
      : hdsMaterial.MaterialType.ADAPTIVE;
  }

  static level(): hdsMaterial.MaterialLevel {
    return MaterialPolicy.supported()
      ? hdsMaterial.MaterialLevel.ADAPTIVE
      : hdsMaterial.MaterialLevel.SMOOTH;
  }

  /**
   * 按钮类自定义材质承载（docs/design.md 3.4）。
   *
   * uiMaterial 的沉浸材质自 API 26 提供，兼容基线是 6.1.0(23)，因此先用
   * apiAvailable 做版本闸门；旧设备直接返回 undefined，由调用方回落到
   * CARD_BG + 淡亮边，保证“材质消失后控件仍可见可点”。
   */
  static capsuleMaterial(lightColor: string): uiMaterial.Material | undefined {
    if (!deviceInfo.apiAvailable('26.0.0')) {
      return undefined;
    }
    if (!MaterialPolicy.immersive()) {
      return undefined;
    }
    try {
      if (!uiMaterial.isImmersiveMaterialSupported()) {
        return undefined;
      }
      return new uiMaterial.ImmersiveMaterial({
        style: uiMaterial.ImmersiveStyle.REGULAR,
        applyShadow: true,
        interactive: true,
        lightEffect: { color: lightColor }
      });
    } catch (error) {
      return undefined;
    }
  }

  /** 走查用的状态文案，页面不需要自己拼字符串。 */
  static summary(): Resource {
    if (!MaterialPolicy.enabled()) {
      return $r('app.string.materialDisabled');
    }
    if (!MaterialPolicy.supported()) {
      return $r('app.string.materialFallback');
    }
    return $r('app.string.materialEnabled');
  }
}
