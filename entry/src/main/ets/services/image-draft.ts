import { StickerImageService } from './sticker-image';

/**
 * 图片编辑草稿：只跟踪本次编辑中新生成的图片文件。
 *
 * 页面在选图/抠图开始时 begin() 获取令牌，新文件生成后 accept() 接管；
 * 过期异步结果由 accept() 自动回收，保存成功 settle(true) 释放所有权，
 * 已提交的持久化图片不会被 clear()/dispose() 删除。
 */
export class ImageDraft {
  /** 单调递增令牌；不复用，避免旧异步结果在新一轮编辑中“复活”。 */
  private serial: number = 0;
  private activeToken: number = 0;
  private ownedUri: string = '';
  private savingLocked: boolean = false;
  private disposed: boolean = false;

  constructor() {
  }

  /** 开始新一轮选图/抠图，保留当前草稿直到新图被 accept 接管。 */
  begin(): number {
    this.serial += 1;
    const token: number = this.serial;
    if (this.disposed || this.savingLocked) {
      this.activeToken = 0;
      return token;
    }
    this.activeToken = token;
    return token;
  }

  /**
   * 接管 token 对应的新文件；过期、保存中或已离页时自动删除该新文件并返回 false。
   * 接管成功时清掉上一张草稿文件。
   */
  accept(token: number, uri: string): boolean {
    if (uri.length === 0) {
      return false;
    }
    const stale: boolean = this.disposed || this.savingLocked || token <= 0 ||
      token !== this.activeToken;
    if (stale) {
      if (uri !== this.ownedUri) {
        StickerImageService.remove(uri);
      }
      return false;
    }
    const previous: string = this.ownedUri;
    this.ownedUri = uri;
    if (previous.length > 0 && previous !== uri) {
      StickerImageService.remove(previous);
    }
    return true;
  }

  /** 清除当前草稿并作废所有未完成令牌。 */
  clear(): void {
    this.activeToken = 0;
    if (this.savingLocked) {
      return;
    }
    this.recycleOwned();
  }

  /** 离页清理草稿；保存提交中则等 settle 决定所有权归属。 */
  dispose(): void {
    this.disposed = true;
    this.activeToken = 0;
    if (!this.savingLocked) {
      this.recycleOwned();
    }
  }

  /** 锁定提交并失效旧异步结果。 */
  saving(): void {
    this.savingLocked = true;
    this.activeToken = 0;
  }

  /**
   * 提交结果：成功时释放所有权（不删除已入库图片），
   * 失败时保留草稿供重试，已离页则立即回收。
   */
  settle(ok: boolean): void {
    this.activeToken = 0;
    this.savingLocked = false;
    if (ok) {
      this.ownedUri = '';
      return;
    }
    if (this.disposed) {
      this.recycleOwned();
    }
  }

  private recycleOwned(): void {
    const uri: string = this.ownedUri;
    this.ownedUri = '';
    if (uri.length > 0) {
      StickerImageService.remove(uri);
    }
  }
}
