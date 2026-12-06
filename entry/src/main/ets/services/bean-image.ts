import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { subjectSegmentation } from '@kit.CoreVisionKit';
import { StorageService } from './storage';

/**
 * 豆子图片：系统相册选择 + 复制到应用沙箱。
 *
 * PhotoViewPicker 返回的媒体 URI 跨进程/重启不保证可直接复用，因此选完后
 * 复制到 `filesDir`，把 `file://` 沙箱路径存进 Bean.imageUri。
 */
export class BeanImageService {
  /** 选择一张图片并复制到沙箱；失败/取消返回 null。 */
  static async pick(beanId: string): Promise<string | null> {
    try {
      const picker: photoAccessHelper.PhotoViewPicker = new photoAccessHelper.PhotoViewPicker();
      const options: photoAccessHelper.PhotoSelectOptions = new photoAccessHelper.PhotoSelectOptions();
      options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
      options.maxSelectNumber = 1;
      const result: photoAccessHelper.PhotoSelectResult = await picker.select(options);
      if (result.photoUris.length === 0) {
        return null;
      }
      const context: common.Context | null = StorageService.appContext();
      if (context === null) {
        return null;
      }
      const dest: string = `${context.filesDir}/bean_${beanId}_${Date.now()}.jpg`;
      const file: fileIo.File = fileIo.openSync(result.photoUris[0], fileIo.OpenMode.READ_ONLY);
      try {
        fileIo.copyFileSync(file.fd, dest);
      } finally {
        fileIo.closeSync(file);
      }
      return `file://${dest}`;
    } catch (error) {
      return null;
    }
  }

  /** 是否已抠图（透明 PNG）。 */
  static isCutout(imageUri: string): boolean {
    return imageUri.indexOf('_cut_') >= 0;
  }

  /**
   * 抠图：用系统主体分割提取豆袋/豆罐，输出透明 PNG。
   * 设备不支持或未识别到主体时返回 null，由调用方回退原图。
   */
  static async cutout(originUri: string, beanId: string): Promise<string | null> {
    const context: common.Context | null = StorageService.appContext();
    if (context === null) {
      return null;
    }
    if (!canIUse('SystemCapability.AI.Vision.SubjectSegmentation')) {
      return null;
    }
    const sourcePath: string = originUri.startsWith('file://') ? originUri.substring(7) : originUri;
    let pixelMap: image.PixelMap | null = null;
    let foreground: image.PixelMap | null = null;
    let imageSource: image.ImageSource | null = null;
    try {
      const file: fileIo.File = fileIo.openSync(sourcePath, fileIo.OpenMode.READ_ONLY);
      imageSource = image.createImageSource(file.fd);
      pixelMap = await imageSource.createPixelMap({
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      fileIo.closeSync(file);

      const ready: boolean = await subjectSegmentation.init();
      if (!ready) {
        return null;
      }
      const result: subjectSegmentation.SegmentationResult =
        await subjectSegmentation.doSegmentation({ pixelMap: pixelMap }, {
          maxCount: 1,
          enableSubjectDetails: true,
          enableSubjectForegroundImage: true
        });
      const details: subjectSegmentation.SubjectResult[] | undefined = result.subjectDetails;
      if (details !== undefined && details.length > 0) {
        foreground = details[0].foregroundImage;
      } else if (result.subjectCount > 0) {
        foreground = result.fullSubject.foregroundImage;
      }
      if (foreground === null) {
        return null;
      }

      const dest: string = `${context.filesDir}/bean_${beanId}_cut_${Date.now()}.png`;
      const out: fileIo.File = fileIo.openSync(dest,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      const packer: image.ImagePacker = image.createImagePacker();
      try {
        await packer.packToFile(foreground, out.fd, { format: 'image/png', quality: 100 });
      } finally {
        fileIo.closeSync(out);
        await packer.release();
      }
      return `file://${dest}`;
    } catch (error) {
      return null;
    } finally {
      if (foreground !== null) {
        foreground.release();
      }
      if (pixelMap !== null) {
        pixelMap.release();
      }
      if (imageSource !== null) {
        imageSource.release();
      }
      await subjectSegmentation.release().catch(() => {
      });
    }
  }

  /** 只删除应用沙箱里的副本，避免误删相册原图。 */
  static remove(imageUri: string): void {
    const context: common.Context | null = StorageService.appContext();
    if (context === null || imageUri.indexOf(context.filesDir) < 0) {
      return;
    }
    const path: string = imageUri.startsWith('file://') ? imageUri.substring(7) : imageUri;
    try {
      fileIo.unlinkSync(path);
    } catch (error) {
      // 文件已不存在时忽略。
    }
  }
}
