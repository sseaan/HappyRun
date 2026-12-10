import { STICKER_PREFIX_BEAN, StickerImageService } from './sticker-image';

/**
 * 豆子图片的薄封装：沿用既有调用点，实际能力由 StickerImageService 提供。
 */
export class BeanImageService {
  /** 选择一张图片并复制到沙箱；失败/取消返回 null。 */
  static async pick(beanId: string): Promise<string | null> {
    return StickerImageService.pick(STICKER_PREFIX_BEAN, beanId);
  }

  /** 是否已抠图（透明 PNG）。 */
  static isCutout(imageUri: string): boolean {
    return StickerImageService.isCutout(imageUri);
  }

  /** 抠图：用系统主体分割提取豆袋/豆罐，输出透明 PNG。 */
  static async cutout(originUri: string, beanId: string): Promise<string | null> {
    return StickerImageService.cutout(originUri, STICKER_PREFIX_BEAN, beanId);
  }

  /** 只删除应用沙箱里的副本，避免误删相册原图。 */
  static remove(imageUri: string): void {
    StickerImageService.remove(imageUri);
  }
}
