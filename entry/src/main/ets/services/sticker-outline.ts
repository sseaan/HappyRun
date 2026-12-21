import { taskpool } from '@kit.ArkTS';

/** 池线程描边结果：RGBA_8888 紧凑像素缓冲与输出尺寸。 */
export interface StickerOutlineResult {
  width: number;
  height: number;
  pixels: ArrayBuffer;
}

/**
 * 咖啡贴纸白色描边（TaskPool 池线程执行）。
 *
 * 输入为 RGBA_8888 / BGRA_8888 原始像素缓冲（可能含 stride 行填充），
 * 先在池线程求主体 alpha 包围盒，再裁到「包围盒 + 描边边距」，
 * 用 5-7 倒角距离变换做 alpha 膨胀，输出新的紧凑 RGBA_8888 缓冲。
 * 任何尺寸/stride/缓冲异常都抛出错误，由主线程安全降级为无描边前景。
 */
export function computeWhiteOutlineTask(pixels: ArrayBuffer, width: number, height: number,
  stride: number, bgra: boolean, premultiplied: boolean): StickerOutlineResult {
  'use concurrent';
  const alphaThreshold: number = 24;
  const chamferOrth: number = 5;
  const chamferDiag: number = 7;
  const distInf: number = 1 << 28;
  const outlineRatio: number = 0.025;
  const outlineMin: number = 5;
  const outlineMax: number = 18;
  const maxDimension: number = 4096;
  const maxOutputBytes: number = 64 * 1024 * 1024;

  if (!Number.isInteger(width) || !Number.isInteger(height) ||
    width <= 0 || height <= 0 || width > maxDimension || height > maxDimension) {
    throw new Error('Invalid outline input size');
  }
  if (!Number.isInteger(stride) || stride < width * 4) {
    throw new Error('Invalid outline stride');
  }
  const rowBytes: number = stride * height;
  if (!Number.isSafeInteger(rowBytes) || rowBytes <= 0 || rowBytes > pixels.byteLength) {
    throw new Error('Invalid outline pixel buffer');
  }
  const src: Uint8Array = new Uint8Array(pixels);

  // 主体 alpha 包围盒；裁剪后贴纸在列表/月历里更饱满，也给描边留出边距。
  let left: number = width;
  let top: number = height;
  let right: number = -1;
  let bottom: number = -1;
  for (let y = 0; y < height; y++) {
    const row: number = y * stride;
    for (let x = 0; x < width; x++) {
      if (src[row + x * 4 + 3] >= alphaThreshold) {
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
    throw new Error('Empty subject');
  }

  const subjectWidth: number = right - left + 1;
  const subjectHeight: number = bottom - top + 1;
  const radius: number = Math.min(outlineMax,
    Math.max(outlineMin,
      Math.round(Math.min(subjectWidth, subjectHeight) * outlineRatio)));
  const pad: number = radius + 2;
  const outWidth: number = subjectWidth + pad * 2;
  const outHeight: number = subjectHeight + pad * 2;
  if (!Number.isInteger(outWidth) || !Number.isInteger(outHeight) ||
    outWidth <= 0 || outHeight <= 0 || outWidth > maxDimension || outHeight > maxDimension) {
    throw new Error('Invalid outline output size');
  }
  const total: number = outWidth * outHeight;
  const outBytes: number = total * 4;
  if (!Number.isSafeInteger(total) || !Number.isSafeInteger(outBytes) ||
    outBytes <= 0 || outBytes > maxOutputBytes) {
    throw new Error('Invalid outline output buffer');
  }
  const outBuffer: ArrayBuffer = new ArrayBuffer(outBytes);
  const outPixels: Uint8Array = new Uint8Array(outBuffer);
  const mask: Uint8Array = new Uint8Array(total);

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
      outPixels[outOffset] = bgra ? src[srcOffset + 2] : src[srcOffset];
      outPixels[outOffset + 1] = src[srcOffset + 1];
      outPixels[outOffset + 2] = bgra ? src[srcOffset] : src[srcOffset + 2];
      outPixels[outOffset + 3] = alpha;
      if (alpha >= alphaThreshold) {
        mask[y * outWidth + x] = 1;
      }
    }
  }

  // 5-7 倒角距离变换：正向 + 反向两次扫描，得到每个背景像素到主体的近似距离。
  const dist: Int32Array = new Int32Array(total);
  for (let index = 0; index < total; index++) {
    dist[index] = mask[index] === 1 ? 0 : distInf;
  }
  for (let y = 0; y < outHeight; y++) {
    for (let x = 0; x < outWidth; x++) {
      const index: number = y * outWidth + x;
      if (dist[index] === 0) {
        continue;
      }
      let best: number = dist[index];
      if (x > 0) {
        best = Math.min(best, dist[index - 1] + chamferOrth);
      }
      if (y > 0) {
        best = Math.min(best, dist[index - outWidth] + chamferOrth);
        if (x > 0) {
          best = Math.min(best, dist[index - outWidth - 1] + chamferDiag);
        }
        if (x < outWidth - 1) {
          best = Math.min(best, dist[index - outWidth + 1] + chamferDiag);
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
        best = Math.min(best, dist[index + 1] + chamferOrth);
      }
      if (y < outHeight - 1) {
        best = Math.min(best, dist[index + outWidth] + chamferOrth);
        if (x < outWidth - 1) {
          best = Math.min(best, dist[index + outWidth + 1] + chamferDiag);
        }
        if (x > 0) {
          best = Math.min(best, dist[index + outWidth - 1] + chamferDiag);
        }
      }
      dist[index] = best;
    }
  }

  // 只给主体外侧上白边；最外缘做 2px 羽化，缩小后不毛糙。
  const limit: number = radius * chamferOrth;
  const feather: number = chamferOrth * 2;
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
    outPixels[offset] = white;
    outPixels[offset + 1] = white;
    outPixels[offset + 2] = white;
    outPixels[offset + 3] = alpha;
  }

  const result: StickerOutlineResult = {
    width: outWidth,
    height: outHeight,
    pixels: outBuffer
  };
  return result;
}

/**
 * 主线程薄封装：把描边计算投递到 TaskPool，并把输入像素缓冲所有权转移给池线程，
 * 避免整块像素二次拷贝。任务失败、参数异常或返回值异常统一返回 null，
 * 由调用方按“无描边前景”安全降级。
 */
export class StickerOutlineRunner {
  static async run(pixels: ArrayBuffer, width: number, height: number, stride: number,
    bgra: boolean, premultiplied: boolean): Promise<StickerOutlineResult | null> {
    try {
      if (pixels === null || pixels === undefined || pixels.byteLength <= 0) {
        return null;
      }
      const task: taskpool.Task = new taskpool.Task(
        computeWhiteOutlineTask, pixels, width, height, stride, bgra, premultiplied);
      task.setTransferList([pixels]);
      const raw: Object = await taskpool.execute(task, taskpool.Priority.MEDIUM);
      if (raw === null || raw === undefined) {
        return null;
      }
      const result: StickerOutlineResult = raw as StickerOutlineResult;
      if (!Number.isInteger(result.width) || !Number.isInteger(result.height) ||
        result.width <= 0 || result.height <= 0 ||
        result.width > 4096 || result.height > 4096) {
        return null;
      }
      if (result.pixels === null || result.pixels === undefined) {
        return null;
      }
      const expected: number = result.width * result.height * 4;
      if (!Number.isSafeInteger(expected) || result.pixels.byteLength !== expected) {
        return null;
      }
      return result;
    } catch (error) {
      return null;
    }
  }
}
