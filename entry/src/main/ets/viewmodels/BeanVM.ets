import { Bean, StorageEvent } from '../domain/bean';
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
 * 内部复用按原始文本缓存的只读解码结果，所有对外返回的 Bean 及其嵌套数组 /
 * 时间轴事件均为独立副本，调用方修改返回值不会污染缓存或未保存草稿。
 */
export class BeanVM {
  private static cachedRaw: string = '';
  private static cachedBeans: Bean[] = [];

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

  /** 当前存储原文，供页面判断数据是否真的变化，避免同原文重复解码/重建。 */
  static rawData(): string {
    return BeanVM.raw();
  }

  /** 内部只读缓存：调用方只能读取，不得修改对象、字段或嵌套数据，也不得对外返回。 */
  private static readOnlyBeans(): Bean[] {
    const raw: string = BeanVM.raw();
    if (BeanVM.cachedRaw === raw) {
      return BeanVM.cachedBeans;
    }
    try {
      const decoded: Bean[] = BeanCodec.decodeList(raw);
      BeanVM.cachedRaw = raw;
      BeanVM.cachedBeans = decoded;
      return decoded;
    } catch (error) {
      // 坏原文按空列表处理并缓存，避免重复 find/查询反复解码抛错；原文变化后自然重试。
      const empty: Bean[] = [];
      BeanVM.cachedRaw = raw;
      BeanVM.cachedBeans = empty;
      return empty;
    }
  }

  private static cloneBean(bean: Bean): Bean {
    const processes: number[] = bean.processes.slice();
    const flavors: string[] = bean.flavors.slice();
    const events: StorageEvent[] = [];
    for (let index = 0; index < bean.storageEvents.length; index++) {
      const event: StorageEvent = bean.storageEvents[index];
      events.push(new StorageEvent(event.at, event.opened, event.refrigerated));
    }
    return new Bean(bean.id, bean.name, bean.grams, bean.remainGrams, bean.price,
      bean.origin, bean.roast, bean.estate, processes, bean.variety, bean.altitude,
      bean.roastDate, flavors, bean.category, bean.composition, bean.restDays,
      bean.peakDays, bean.imageUri, bean.roaster, bean.blendComponents, bean.storageOpened,
      bean.storageRefrigerated, events, bean.doseGrams, bean.yieldGrams,
      bean.extractionSeconds, bean.waterTempC, bean.grinderSetting, bean.flowRate);
  }

  static beans(): Bean[] {
    const source: Bean[] = BeanVM.readOnlyBeans();
    const result: Bean[] = [];
    for (let index = 0; index < source.length; index++) {
      result.push(BeanVM.cloneBean(source[index]));
    }
    return result;
  }

  static find(beanId: string): Bean | null {
    const list: Bean[] = BeanVM.readOnlyBeans();
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === beanId) {
        return BeanVM.cloneBean(list[index]);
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
    return BeanVM.readOnlyBeans().length;
  }
}
