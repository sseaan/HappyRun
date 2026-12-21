import { fileIo } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { common } from '@kit.AbilityKit';
import { image } from '@kit.ImageKit';
import { subjectSegmentation } from '@kit.CoreVisionKit';
import { StorageService } from './storage';
import { StickerOutlineRunner } from './sticker-outline';

/** 沙箱文件名前缀：区分豆子与咖啡贴纸，便于排查与清理。 */
export const STICKER_PREFIX_BEAN: string = 'bean';
export const STICKER_PREFIX_COFFEE: string = 'coffee';

/** 分割输入最长边上限：豆子与咖啡共用，解码前按元数据等比缩小且不放大。 */
export const STICKER_SEGMENT_MAX_SIDE: number = 2048;
/** 元数据尺寸合理性上限：异常尺寸直接拒绝，不退回无限制解码。 */
const STICKER_SOURCE_MAX_SIDE: number = 65535;
/** 咖啡贴纸描边前前景最长边上限。 */
const STICKER_MAX_SIDE: number = 900;
/** 描边输入像素缓冲大小上限（900px RGBA 含行填充远小于该值）。 */
const STICKER_MAX_OUTLINE_SOURCE_BYTES: number = 16 * 1024 * 1024;
/** 沙箱文件名安全长度与同毫秒去重序列。 */
const STICKER_OWNER_MAX_LENGTH: number = 40;
const STICKER_NAME_MAX_LENGTH: number = 160;
let stickerFileSerial: number = 0;
/** 分割任务串行队列：上一个任务成功或失败后都会继续下一个，不会卡队列。 */
let segmentationTail: Promise<void> = Promise.resolve();

/** 解码目标尺寸（纯数据，便于测试与复用）。 */
export interface StickerSize {
  width: number;
  height: number;
}

class StickerTarget {
  readonly finalPath: string;
  readonly tempPath: string;

  constructor(finalPath: string, tempPath: string) {
    this.finalPath = finalPath;
    this.tempPath = tempPath;
  }
}

function isValidPixelSize(width: number, height: number): boolean {
  return Number.isInteger(width) && Number.isInteger(height) &&
    width > 0 && height > 0 &&
    width <= STICKER_SOURCE_MAX_SIDE && height <= STICKER_SOURCE_MAX_SIDE;
}

/**
 * 根据原图元数据计算等比解码目标尺寸：最长边不超过 STICKER_SEGMENT_MAX_SIDE，
 * 原本不超过上限时不放大。任何非正、非整数、非有限或异常超大尺寸返回 null，
 * 调用方不得回退到无 desiredSize 的无限解码。
 */
export function segmentationDesiredSize(width: number, height: number): StickerSize | null {
  if (!isValidPixelSize(width, height)) {
    return null;
  }
  const maxSide: number = Math.max(width, height);
  const ratio: number = Math.min(1, STICKER_SEGMENT_MAX_SIDE / maxSide);
  const desiredWidth: number = Math.min(STICKER_SEGMENT_MAX_SIDE,
    Math.max(1, Math.round(width * ratio)));
  const desiredHeight: number = Math.min(STICKER_SEGMENT_MAX_SIDE,
    Math.max(1, Math.round(height * ratio)));
  const size: StickerSize = { width: desiredWidth, height: desiredHeight };
  return size;
}

/** 读取 PixelMap 信息并确保最长边不超过上限；超出时等比缩小一次后复核。 */
async function readPixelMapInfoWithinLimit(map: image.PixelMap,
  maxSideLimit: number): Promise<image.ImageInfo | null> {
  try {
    let info: image.ImageInfo = await map.getImageInfo();
    for (let attempt = 0; attempt < 2; attempt++) {
      if (info === null || info === undefined || info.size === null || info.size === undefined) {
        return null;
      }
      const width: number = info.size.width;
      const height: number = info.size.height;
      if (!isValidPixelSize(width, height)) {
        return null;
      }
      const maxSide: number = Math.max(width, height);
      if (maxSide <= maxSideLimit) {
        return info;
      }
      if (attempt > 0) {
        return null;
      }
      const ratio: number = maxSideLimit / maxSide;
      await map.scale(ratio, ratio, image.AntiAliasingLevel.HIGH);
      info = await map.getImageInfo();
    }
    return null;
  } catch (error) {
    return null;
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

async function closeFileQuietly(file: fileIo.File | null): Promise<void> {
  if (file === null) {
    return;
  }
  try {
    await fileIo.close(file);
  } catch (error) {
  }
}

async function unlinkQuietly(path: string): Promise<void> {
  if (path.length === 0) {
    return;
  }
  try {
    await fileIo.unlink(path);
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

async function releaseImageSourceQuietly(source: image.ImageSource | null): Promise<void> {
  if (source === null) {
    return;
  }
  try {
    await source.release();
  } catch (error) {
  }
}

/** 收集所有需要释放的 PixelMap（含 fullSubject 与全部 subjectDetails），按引用去重。 */
function ownPixelMap(maps: image.PixelMap[], map: image.PixelMap | null | undefined): void {
  if (map === null || map === undefined) {
    return;
  }
  if (maps.indexOf(map) >= 0) {
    return;
  }
  maps.push(map);
}

/** 每个 PixelMap 恰好释放一次；单个 release 失败不影响其余释放。 */
async function releasePixelMapsQuietly(maps: image.PixelMap[]): Promise<void> {
  const length: number = maps.length;
  for (let index = length - 1; index >= 0; index--) {
    const map: image.PixelMap = maps[index];
    try {
      await map.release();
    } catch (error) {
    }
  }
  maps.length = 0;
}

/** 尽早释放不再使用的 PixelMap（按引用跳过保留项），其余留待 finally 兜底。 */
async function releaseOwnedMapsExcept(owned: image.PixelMap[], keep: image.PixelMap | null): Promise<void> {
  const remaining: image.PixelMap[] = [];
  const releasing: image.PixelMap[] = [];
  for (let index = 0; index < owned.length; index++) {
    const map: image.PixelMap = owned[index];
    if (keep !== null && map === keep) {
      remaining.push(map);
    } else {
      releasing.push(map);
    }
  }
  owned.length = 0;
  for (let index = 0; index < remaining.length; index++) {
    owned.push(remaining[index]);
  }
  await releasePixelMapsQuietly(releasing);
}

/**
 * 从分割结果中选取前景并登记全部前景 PixelMap 的所有权。
 * fullSubject 与 subjectDetails 中的每一份 PixelMap（即使未被选中）都会登记，
 * 由调用方 finally 统一恰好释放一次。
 */
function collectSegmentationMaps(result: subjectSegmentation.SegmentationResult,
  owned: image.PixelMap[]): image.PixelMap | null {
  if (result === null || result === undefined) {
    return null;
  }
  const details: subjectSegmentation.SubjectResult[] | undefined = result.subjectDetails;
  let firstDetail: image.PixelMap | null = null;
  if (details !== undefined && details !== null) {
    for (let index = 0; index < details.length; index++) {
      const detail: subjectSegmentation.SubjectResult = details[index];
      if (detail === undefined || detail === null) {
        continue;
      }
      const detailMap: image.PixelMap = detail.foregroundImage;
      ownPixelMap(owned, detailMap);
      if (index === 0 && detailMap !== undefined && detailMap !== null) {
        firstDetail = detailMap;
      }
    }
  }
  let fullMap: image.PixelMap | null = null;
  const fullSubject: subjectSegmentation.SubjectResult = result.fullSubject;
  if (fullSubject !== undefined && fullSubject !== null) {
    const subjectMap: image.PixelMap = fullSubject.foregroundImage;
    ownPixelMap(owned, subjectMap);
    if (subjectMap !== undefined && subjectMap !== null) {
      fullMap = subjectMap;
    }
  }
  const hasDetails: boolean = details !== undefined && details !== null && details.length > 0;
  if (hasDetails) {
    return firstDetail;
  }
  if (result.subjectCount > 0) {
    return fullMap;
  }
  return null;
}

/** 串行执行分割/抠图任务；上一个任务无论成功或异常都不会阻塞后续任务。 */
function enqueueSegmentationTask(task: () => Promise<string | null>): Promise<string | null> {
  const result: Promise<string | null> = segmentationTail.then(
    (): Promise<string | null> => task(),
    (): Promise<string | null> => task());
  segmentationTail = result.then((): void => {
  }, (): void => {
  });
  return result;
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
      sourceFile = await fileIo.open(result.photoUris[0], fileIo.OpenMode.READ_ONLY);
      await fileIo.copyFile(sourceFile.fd, tempPath);
      const openedSource: fileIo.File = sourceFile;
      sourceFile = null;
      await closeFileQuietly(openedSource);
      await fileIo.rename(tempPath, target.finalPath);
      tempPath = '';
      return `file://${target.finalPath}`;
    } catch (error) {
      return null;
    } finally {
      await closeFileQuietly(sourceFile);
      await unlinkQuietly(tempPath);
    }
  }

  /** 是否已抠图（透明 PNG）。 */
  static isCutout(imageUri: string): boolean {
    return imageUri.indexOf('_cut_') >= 0;
  }

  /**
   * 抠图：用系统主体分割提取豆袋/杯子等主体，输出透明 PNG。
   * 设备不支持或未识别到主体时返回 null，由调用方回退原图。
   * 任务内部串行执行，避免多个大图解码/分割同时抢占系统资源。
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
    try {
      return await enqueueSegmentationTask(
        (): Promise<string | null> =>
          StickerImageService.cutoutExclusive(originUri, prefix, ownerId, context));
    } catch (error) {
      return null;
    }
  }

  /** 按元数据等比生成 desiredSize 解码分割输入；异常尺寸直接拒绝，绝不无限解码。 */
  private static async decodeSegmentationInput(sourcePath: string): Promise<image.PixelMap | null> {
    let inputFile: fileIo.File | null = null;
    let imageSource: image.ImageSource | null = null;
    let pixelMap: image.PixelMap | null = null;
    try {
      inputFile = await fileIo.open(sourcePath, fileIo.OpenMode.READ_ONLY);
      imageSource = image.createImageSource(inputFile.fd);
      const metadata: image.ImageInfo = await imageSource.getImageInfo();
      if (metadata === null || metadata === undefined ||
        metadata.size === null || metadata.size === undefined) {
        return null;
      }
      const desired: StickerSize | null =
        segmentationDesiredSize(metadata.size.width, metadata.size.height);
      if (desired === null) {
        return null;
      }
      const decodingOptions: image.DecodingOptions = {
        desiredSize: { width: desired.width, height: desired.height },
        desiredPixelFormat: image.PixelMapFormat.RGBA_8888
      };
      pixelMap = await imageSource.createPixelMap(decodingOptions);
      if (pixelMap === null || pixelMap === undefined) {
        return null;
      }
      // 极少数平台忽略 desiredSize 时兜底缩小，仍保证分割输入不超过上限。
      if (await readPixelMapInfoWithinLimit(pixelMap, STICKER_SEGMENT_MAX_SIDE) === null) {
        return null;
      }
      const result: image.PixelMap = pixelMap;
      pixelMap = null;
      return result;
    } catch (error) {
      return null;
    } finally {
      await releasePixelMapQuietly(pixelMap);
      await releaseImageSourceQuietly(imageSource);
      await closeFileQuietly(inputFile);
    }
  }

  /** 分割 + 描边 + 打包入库；由串行队列独占执行，finally 释放全部 PixelMap。 */
  private static async cutoutExclusive(originUri: string, prefix: string, ownerId: string,
    context: common.Context): Promise<string | null> {
    const sourcePath: string = originUri.startsWith('file://') ? originUri.substring(7) : originUri;
    const ownedMaps: image.PixelMap[] = [];
    let segmentationTouched: boolean = false;
    let outFile: fileIo.File | null = null;
    let packer: image.ImagePacker | null = null;
    let tempPath: string = '';
    try {
      const inputMap: image.PixelMap | null = await StickerImageService.decodeSegmentationInput(sourcePath);
      if (inputMap === null) {
        return null;
      }
      ownPixelMap(ownedMaps, inputMap);

      segmentationTouched = true;
      const ready: boolean = await subjectSegmentation.init();
      if (!ready) {
        return null;
      }
      const result: subjectSegmentation.SegmentationResult =
        await subjectSegmentation.doSegmentation({ pixelMap: inputMap }, {
          maxCount: 1,
          enableSubjectDetails: true,
          enableSubjectForegroundImage: true
        });
      const foreground: image.PixelMap | null = collectSegmentationMaps(result, ownedMaps);
      if (foreground === null) {
        return null;
      }
      // 描边/打包前释放已不再使用的分割输入与其他非前景 PixelMap，降低峰值内存。
      await releaseOwnedMapsExcept(ownedMaps, foreground);

      // 咖啡贴纸需要白色描边；豆子保持原样。描边在 TaskPool 中计算，失败回退无描边前景。
      let output: image.PixelMap = foreground;
      if (prefix === STICKER_PREFIX_COFFEE) {
        const outlined: image.PixelMap | null = await StickerImageService.withWhiteOutline(foreground);
        if (outlined !== null) {
          ownPixelMap(ownedMaps, outlined);
          output = outlined;
        }
      }

      const target: StickerTarget | null = allocateStickerPath(context.filesDir, prefix, ownerId, true);
      if (target === null) {
        return null;
      }
      tempPath = target.tempPath;
      outFile = await fileIo.open(tempPath,
        fileIo.OpenMode.READ_WRITE | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC);
      packer = image.createImagePacker();
      await packer.packToFile(output, outFile.fd, { format: 'image/png', quality: 100 });
      const openedOut: fileIo.File = outFile;
      outFile = null;
      await closeFileQuietly(openedOut);
      await fileIo.rename(tempPath, target.finalPath);
      tempPath = '';
      return `file://${target.finalPath}`;
    } catch (error) {
      return null;
    } finally {
      await closeFileQuietly(outFile);
      if (packer !== null) {
        try {
          await packer.release();
        } catch (error) {
        }
      }
      await unlinkQuietly(tempPath);
      await releasePixelMapsQuietly(ownedMaps);
      if (segmentationTouched) {
        try {
          await subjectSegmentation.release();
        } catch (error) {
        }
      }
    }
  }

  /**
   * 给抠图加一圈白色描边（咖啡贴纸用）。
   *
   * 先把过大的前景缩到 900px 内，再读取像素并校验 stride/缓冲；
   * 多轮像素计算（包围盒、裁剪、5-7 倒角距离变换、白边羽化）在 TaskPool 池线程执行，
   * 输入缓冲通过 transferList 转移避免二次拷贝。任何一步失败返回 null，由调用方回退无描边原图。
   */
  private static async withWhiteOutline(source: image.PixelMap): Promise<image.PixelMap | null> {
    try {
      const info: image.ImageInfo | null = await readPixelMapInfoWithinLimit(source, STICKER_MAX_SIDE);
      if (info === null) {
        return null;
      }
      const width: number = info.size.width;
      const height: number = info.size.height;
      if (info.alphaType === image.AlphaType.OPAQUE) {
        return null;
      }
      const bgra: boolean = info.pixelFormat === image.PixelMapFormat.BGRA_8888;
      if (info.pixelFormat !== image.PixelMapFormat.RGBA_8888 && !bgra) {
        return null;
      }

      const minStride: number = width * 4;
      if (!Number.isSafeInteger(minStride)) {
        return null;
      }
      const reportedStride: number = info.stride;
      let stride: number = minStride;
      if (reportedStride !== undefined && reportedStride !== null && reportedStride !== 0) {
        if (!Number.isInteger(reportedStride) || reportedStride < minStride) {
          return null;
        }
        stride = reportedStride;
      }
      const requiredBytes: number = stride * height;
      if (!Number.isSafeInteger(requiredBytes) || requiredBytes <= 0) {
        return null;
      }
      const pixelBytes: number = source.getPixelBytesNumber();
      if (!Number.isInteger(pixelBytes) || pixelBytes < requiredBytes ||
        pixelBytes > STICKER_MAX_OUTLINE_SOURCE_BYTES) {
        return null;
      }

      const srcBuffer: ArrayBuffer = new ArrayBuffer(pixelBytes);
      await source.readPixelsToBuffer(srcBuffer);
      const premultiplied: boolean = info.alphaType !== image.AlphaType.UNPREMUL;
      const result = await StickerOutlineRunner.run(
        srcBuffer, width, height, stride, bgra, premultiplied);
      if (result === null) {
        return null;
      }
      return await image.createPixelMap(result.pixels, {
        size: { width: result.width, height: result.height },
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
