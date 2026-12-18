import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { subjectSegmentation } from '@kit.CoreVisionKit';
import { StorageService } from './storage';

/** 沙箱文件名前缀：区分豆子与咖啡贴纸，便于排查与清理。 */
export const STICKER_PREFIX_BEAN: string = 'bean';
export const STICKER_PREFIX_COFFEE: string = 'coffee';

/** 咖啡贴纸白边：输出最长边、描边比例（相对主体短边，夹在 5–18px）。 */
const STICKER_MAX_SIDE: number = 900;
const STICKER_OUTLINE_RATIO: number = 0.025;
const STICKER_OUTLINE_MIN: number = 5;
const STICKER_OUTLINE_MAX: number = 18;
/** alpha 低于该值视为背景；倒角距离权重 5/7 近似欧氏距离。 */
const STICKER_ALPHA_THRESHOLD: number = 24;
const STICKER_CHAMFER_ORTH: number = 5;
const STICKER_CHAMFER_DIAG: number = 7;
const STICKER_DIST_INF: number = 1 << 28;
/** 沙箱文件名安全长度与同毫秒去重序列。 */
const STICKER_OWNER_MAX_LENGTH: number = 40;
const STICKER_NAME_MAX_LENGTH: number = 160;
let stickerFileSerial: number = 0;

class StickerTarget {
  readonly finalPath: string;
  readonly tempPath: string;

  constructor(finalPath: string, tempPath: string) {
    this.finalPath = finalPath;
    this.tempPath = tempPath;
  }
}

function isAllowedStickerPrefix(prefix: string): boolean {
  return prefix === STICKER_PREFIX_BEAN || prefix === STICKER_PREFIX_COFFEE;
}

function sanitizeOwnerId(ownerId: string): string {
  const safe: string = ownerId.replace(/[^A-Za-z0-9_-]/g, '_')
    .substring(0, STICKER_OWNER_MAX_LENGTH);
  return safe.length > 0 ? safe : 'draft';
}

function normalizeDirectory(path: string): string {
  let result: string = path;
  while (result.length > 1 && result.charAt(result.length - 1) === '/') {
    result = result.substring(0, result.length - 1);
  }
  return result;
}

function pathExists(path: string): boolean {
  try {
    return fileIo.accessSync(path);
  } catch (error) {
    return false;
  }
}

function allocateStickerPath(filesDir: string, prefix: string, ownerId: string,
  cutout: boolean): StickerTarget | null {
  if (!isAllowedStickerPrefix(prefix)) {
    return null;
  }
  const root: string = normalizeDirectory(filesDir);
  if (root.length === 0) {
    return null;
  }
  const owner: string = sanitizeOwnerId(ownerId);
  const stamp: number = Date.now();
  const extension: string = cutout ? 'png' : 'jpg';
  for (let attempt = 0; attempt < 64; attempt++) {
    stickerFileSerial += 1;
    const stem: string = cutout
      ? `${prefix}_${owner}_cut_${stamp}_${stickerFileSerial}`
      : `${prefix}_${owner}_${stamp}_${stickerFileSerial}`;
    const finalPath: string = `${root}/${stem}.${extension}`;
    const tempPath: string = `${finalPath}.tmp`;
    if (!pathExists(finalPath) && !pathExists(tempPath)) {
      return new StickerTarget(finalPath, tempPath);
    }
  }
  return null;
}

/** 兼容旧版与新版命名：生成前缀、安全 owner、时间戳、可选序号与 .jpg/_cut_*.png。 */
const STICKER_FILE_PATTERN: RegExp =
  /^(?:(?:bean|coffee)_[A-Za-z0-9_-]+_[0-9]+(?:_[0-9]+)?\.jpg|(?:bean|coffee)_[A-Za-z0-9_-]+_cut_[0-9]+(?:_[0-9]+)?\.png)$/;

/** 仅接受本服务生成的 bean_/coffee_ 直接子文件，拒绝目录穿越与相似前缀。 */
function isGeneratedStickerName(name: string): boolean {
  return name.length > 0 && name.length <= STICKER_NAME_MAX_LENGTH &&
    STICKER_FILE_PATTERN.test(name);
}

function closeFileQuietly(file: fileIo.File | null): void {
  if (file === null) {
    return;
  }
  try {
    fileIo.closeSync(file);
  } catch (error) {
  }
}

function unlinkQuietly(path: string): void {
  if (path.length === 0) {
    return;
  }
  try {
    fileIo.unlinkSync(path);
  } catch (error) {
  }
}

async function releasePixelMapQuietly(map: image.PixelMap | null): Promise<void> {
  if (map === null) {
    return;
  }
  try {
    await map.release();
  } catch (error) {
  }
}

/**
 * 贴纸图片：系统相册选择 + 复制到应用沙箱 + 主体分割抠图。
 *
 * PhotoViewPicker 返回的媒体 URI 跨进程/重启不保证可直接复用，因此选完后
 * 复制到 `filesDir`，把 `file://` 沙箱路径存进领域模型（Bean.imageUri /
 * CoffeeLog.imageUri）。裁切结果文件名带 `_cut_`，供展示层判断透明 PNG。
 */
export class StickerImageService {
  /** 选择一张图片并复制到沙箱；失败/取消返回 null，不留下半成品。 */
  static async pick(prefix: string, ownerId: string): Promise<string | null> {
    let sourceFile: fileIo.File | null = null;
    let tempPath: string = '';
    try {
      if (!isAllowedStickerPrefix(prefix)) {
        return null;
      }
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
      const target: StickerTarget | null = allocateStickerPath(context.filesDir, prefix, ownerId, false);
      if (target === null) {
        return null;
      }
      tempPath = target.tempPath;
      sourceFile = fileIo.openSync(result.photoUris[0], fileIo.OpenMode.READ_ONLY);
      fileIo.copyFileSync(sourceFile.fd, tempPath);
      closeFileQuietly(sourceFile);
      sourceFile = null;
      fileIo.renameSync(tempPath, target.finalPath);
      tempPath = '';
      return `file://${target.finalPath}`;
    } catch (error) {
      return null;
    } finally {
      closeFileQuietly(sourceFile);
      unlinkQuietly(tempPath);
    }
  }

  /** 是否已抠图（透明 PNG）。 */
  static isCutout(imageUri: string): boolean {
    return imageUri.indexOf('_cut_') >= 0;
  }

  /**
   * 抠图：用系统主体分割提取豆袋/杯子等主体，输出透明 PNG。
   * 设备不支持或未识别到主体时返回 null，由调用方回退原图。
   */
  static async cutout(originUri: string, prefix: string, ownerId: string): Promise<string | null> {
    const context: common.Context | null = StorageService.appContext();
    if (context === null) {
      return null;
    }
    if (!isAllowedStickerPrefix(prefix)) {
      return null;
    }
    if (!canIUse('SystemCapability.AI.Vision.SubjectSegmentation')) {
      return null;
    }
    const sourcePath: string = originUri.startsWith('file://') ? originUri.substring(7) : originUri;
    let pixelMap: image.PixelMap | null = null;
    let foreground: image.PixelMap | null = null;
    let outlined: image.PixelMap | null = null;
    let imageSource: image.ImageSource | null = null;
    let inputFile: fileIo.File | null = null;
    let outFile: fileIo.File | null = null;
    let packer: image.ImagePacker | null = null;
    let tempPath: string = '';
    try {
      inputFile = fileIo.openSync(sourcePath, fileIo.OpenMode.READ_ONLY);
      imageSource = image.createImageSource(inputFile.fd);
      pixelMap = await imageSource.createPixelMap({
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      });
      closeFileQuietly(inputFile);
      inputFile = null;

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

      // 咖啡贴纸需要白色描边；豆子保持原样。
      if (prefix === STICKER_PREFIX_COFFEE) {
        outlined = await StickerImageService.withWhiteOutline(foreground);
      }
      const output: image.PixelMap = outlined === null ? foreground : outlined;

      const target: StickerTarget | null = allocateStickerPath(context.filesDir, prefix, ownerId, true);
      if (target === null) {
        return null;
      }
      tempPath = target.tempPath;
      outFile = fileIo.openSync(tempPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      packer = image.createImagePacker();
      await packer.packToFile(output, outFile.fd, { format: 'image/png', quality: 100 });
      closeFileQuietly(outFile);
      outFile = null;
      fileIo.renameSync(tempPath, target.finalPath);
      tempPath = '';
      return `file://${target.finalPath}`;
    } catch (error) {
      return null;
    } finally {
      closeFileQuietly(outFile);
      closeFileQuietly(inputFile);
      if (packer !== null) {
        try {
          await packer.release();
        } catch (error) {
        }
      }
      unlinkQuietly(tempPath);
      await releasePixelMapQuietly(outlined);
      await releasePixelMapQuietly(foreground);
      await releasePixelMapQuietly(pixelMap);
      if (imageSource !== null) {
        try {
          await imageSource.release();
        } catch (error) {
        }
      }
      try {
        await subjectSegmentation.release();
      } catch (error) {
      }
    }
  }

  /**
   * 给抠图加一圈白色描边（咖啡贴纸用）。
   *
   * 先把过大的前景缩到 900px 内，再按 alpha 求主体包围盒，裁到「包围盒 + 边距」；
   * 用 5-7 倒角距离变换做 alpha 膨胀，最后输出新的透明 PNG PixelMap。
   * 任何一步失败都返回 null，由调用方回退无描边原图。豆子贴纸不走这里。
   */
  private static async withWhiteOutline(source: image.PixelMap): Promise<image.PixelMap | null> {
    try {
      let info: image.ImageInfo = source.getImageInfoSync();
      const maxSide: number = Math.max(info.size.width, info.size.height);
      if (maxSide > STICKER_MAX_SIDE) {
        const ratio: number = STICKER_MAX_SIDE / maxSide;
        await source.scale(ratio, ratio, image.AntiAliasingLevel.HIGH);
        info = source.getImageInfoSync();
      }
      const width: number = info.size.width;
      const height: number = info.size.height;
      if (width <= 0 || height <= 0 || info.alphaType === image.AlphaType.OPAQUE) {
        return null;
      }
      const bgra: boolean = info.pixelFormat === image.PixelMapFormat.BGRA_8888;
      if (info.pixelFormat !== image.PixelMapFormat.RGBA_8888 && !bgra) {
        return null;
      }

      const stride: number = info.stride > 0 ? info.stride : width * 4;
      const srcBuffer: ArrayBuffer = new ArrayBuffer(source.getPixelBytesNumber());
      await source.readPixelsToBuffer(srcBuffer);
      const src: Uint8Array = new Uint8Array(srcBuffer);

      // 主体 alpha 包围盒；裁剪后贴纸在列表/月历里更饱满，也给描边留出边距。
      let left: number = width;
      let top: number = height;
      let right: number = -1;
      let bottom: number = -1;
      for (let y = 0; y < height; y++) {
        const row: number = y * stride;
        for (let x = 0; x < width; x++) {
          if (src[row + x * 4 + 3] >= STICKER_ALPHA_THRESHOLD) {
            if (x < left) {
              left = x;
            }
            if (x > right) {
              right = x;
            }
            if (y < top) {
              top = y;
            }
            if (y > bottom) {
              bottom = y;
            }
          }
        }
      }
      if (right < left || bottom < top) {
        return null;
      }

      const subjectWidth: number = right - left + 1;
      const subjectHeight: number = bottom - top + 1;
      const radius: number = Math.min(STICKER_OUTLINE_MAX,
        Math.max(STICKER_OUTLINE_MIN,
          Math.round(Math.min(subjectWidth, subjectHeight) * STICKER_OUTLINE_RATIO)));
      const pad: number = radius + 2;
      const outWidth: number = subjectWidth + pad * 2;
      const outHeight: number = subjectHeight + pad * 2;
      const outBuffer: ArrayBuffer = new ArrayBuffer(outWidth * outHeight * 4);
      const pixels: Uint8Array = new Uint8Array(outBuffer);
      const mask: Uint8Array = new Uint8Array(outWidth * outHeight);

      for (let y = 0; y < outHeight; y++) {
        const sy: number = top - pad + y;
        if (sy < 0 || sy >= height) {
          continue;
        }
        for (let x = 0; x < outWidth; x++) {
          const sx: number = left - pad + x;
          if (sx < 0 || sx >= width) {
            continue;
          }
          const srcOffset: number = sy * stride + sx * 4;
          const alpha: number = src[srcOffset + 3];
          if (alpha === 0) {
            continue;
          }
          const outOffset: number = (y * outWidth + x) * 4;
          pixels[outOffset] = bgra ? src[srcOffset + 2] : src[srcOffset];
          pixels[outOffset + 1] = src[srcOffset + 1];
          pixels[outOffset + 2] = bgra ? src[srcOffset] : src[srcOffset + 2];
          pixels[outOffset + 3] = alpha;
          if (alpha >= STICKER_ALPHA_THRESHOLD) {
            mask[y * outWidth + x] = 1;
          }
        }
      }

      // 5-7 倒角距离变换：正向 + 反向两次扫描，得到每个背景像素到主体的近似距离。
      const total: number = outWidth * outHeight;
      const dist: Int32Array = new Int32Array(total);
      for (let index = 0; index < total; index++) {
        dist[index] = mask[index] === 1 ? 0 : STICKER_DIST_INF;
      }
      for (let y = 0; y < outHeight; y++) {
        for (let x = 0; x < outWidth; x++) {
          const index: number = y * outWidth + x;
          if (dist[index] === 0) {
            continue;
          }
          let best: number = dist[index];
          if (x > 0) {
            best = Math.min(best, dist[index - 1] + STICKER_CHAMFER_ORTH);
          }
          if (y > 0) {
            best = Math.min(best, dist[index - outWidth] + STICKER_CHAMFER_ORTH);
            if (x > 0) {
              best = Math.min(best, dist[index - outWidth - 1] + STICKER_CHAMFER_DIAG);
            }
            if (x < outWidth - 1) {
              best = Math.min(best, dist[index - outWidth + 1] + STICKER_CHAMFER_DIAG);
            }
          }
          dist[index] = best;
        }
      }
      for (let y = outHeight - 1; y >= 0; y--) {
        for (let x = outWidth - 1; x >= 0; x--) {
          const index: number = y * outWidth + x;
          if (dist[index] === 0) {
            continue;
          }
          let best: number = dist[index];
          if (x < outWidth - 1) {
            best = Math.min(best, dist[index + 1] + STICKER_CHAMFER_ORTH);
          }
          if (y < outHeight - 1) {
            best = Math.min(best, dist[index + outWidth] + STICKER_CHAMFER_ORTH);
            if (x < outWidth - 1) {
              best = Math.min(best, dist[index + outWidth + 1] + STICKER_CHAMFER_DIAG);
            }
            if (x > 0) {
              best = Math.min(best, dist[index + outWidth - 1] + STICKER_CHAMFER_DIAG);
            }
          }
          dist[index] = best;
        }
      }

      // 只给主体外侧上白边；最外缘做 2px 羽化，缩小后不毛糙。
      const limit: number = radius * STICKER_CHAMFER_ORTH;
      const feather: number = STICKER_CHAMFER_ORTH * 2;
      const premultiplied: boolean = info.alphaType !== image.AlphaType.UNPREMUL;
      for (let index = 0; index < total; index++) {
        if (mask[index] === 1 || dist[index] > limit) {
          continue;
        }
        let alpha: number = 255;
        if (dist[index] > limit - feather) {
          alpha = Math.round(255 * (limit - dist[index]) / feather);
          if (alpha <= 0) {
            continue;
          }
          if (alpha > 255) {
            alpha = 255;
          }
        }
        const white: number = premultiplied ? alpha : 255;
        const offset: number = index * 4;
        pixels[offset] = white;
        pixels[offset + 1] = white;
        pixels[offset + 2] = white;
        pixels[offset + 3] = alpha;
      }

      return await image.createPixelMap(outBuffer, {
        size: { width: outWidth, height: outHeight },
        srcPixelFormat: image.PixelMapFormat.RGBA_8888,
        pixelFormat: image.PixelMapFormat.RGBA_8888,
        editable: false,
        alphaType: premultiplied ? image.AlphaType.PREMUL : image.AlphaType.UNPREMUL
      });
    } catch (error) {
      return null;
    }
  }

  /** 只删除应用沙箱里本服务生成的副本，拒绝路径穿越、相似前缀与非生成文件。 */
  static remove(imageUri: string): void {
    const context: common.Context | null = StorageService.appContext();
    if (context === null || imageUri.length === 0) {
      return;
    }
    const root: string = normalizeDirectory(context.filesDir);
    if (root.length === 0) {
      return;
    }
    const path: string = imageUri.startsWith('file://') ? imageUri.substring(7) : imageUri;
    const directoryPrefix: string = `${root}/`;
    if (!path.startsWith(directoryPrefix)) {
      return;
    }
    const name: string = path.substring(directoryPrefix.length);
    if (!isGeneratedStickerName(name)) {
      return;
    }
    try {
      fileIo.unlinkSync(`${root}/${name}`);
    } catch (error) {
      // 文件已不存在时忽略。
    }
  }
}
