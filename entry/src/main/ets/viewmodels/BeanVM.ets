import { Bean } from '../domain/bean';
import { BeanCodec } from '../domain/library-codec';
import { LibraryVM } from './LibraryVM';

export class BeanKeys {
  static readonly DATA: string = 'beanData';
  static readonly REVISION: string = 'beanRevision';
}

/**
 * 豆仓 ViewModel。
 *
 * 编解码统一由 domain/library-codec 的 BeanCodec 提供；写入统一经 LibraryVM
 * 串行提交并与咖啡记录原子保存，失败不会修改内存或清理图片。
 * 读接口始终返回独立解码的对象，避免调用方修改缓存或未保存草稿影响查询。
 */
export class BeanVM {
  static init(): void {
    if (AppStorage.get<string>(BeanKeys.DATA) === undefined) {
      AppStorage.setOrCreate(BeanKeys.DATA, '');
    }
    if (AppStorage.get<number>(BeanKeys.REVISION) === undefined) {
      AppStorage.setOrCreate(BeanKeys.REVISION, 0);
    }
    LibraryVM.init();
  }

  private static raw(): string {
    const value: string | undefined = AppStorage.get<string>(BeanKeys.DATA);
    return value === undefined ? '' : value;
  }

  static beans(): Bean[] {
    try {
      return BeanCodec.decodeList(BeanVM.raw());
    } catch (error) {
      return [];
    }
  }

  static find(beanId: string): Bean | null {
    const list: Bean[] = BeanVM.beans();
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === beanId) {
        return list[index];
      }
    }
    return null;
  }

  /** 新建记录的 id。 */
  static newId(): string {
    return `${Date.now()}`;
  }

  /**
   * 新增或更新豆子；Promise<boolean> 仅表示提交成功。
   * editing === true 只允许更新已存在记录；false 只允许新增；省略时按 id 匹配。
   */
  static upsert(bean: Bean, editing?: boolean): Promise<boolean> {
    return LibraryVM.upsertBean(bean, editing);
  }

  static remove(beanId: string): Promise<boolean> {
    return LibraryVM.removeBean(beanId);
  }

  /** 扣减剩余克数；禁止超扣，小数按精确十进制保留。 */
  static deduct(beanId: string, grams: number): Promise<boolean> {
    return LibraryVM.deductBean(beanId, grams);
  }

  static totalCount(): number {
    return BeanVM.beans().length;
  }
}
