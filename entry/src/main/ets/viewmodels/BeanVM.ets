import { Bean, BeanRules, StorageEvent } from '../domain/bean';
import { StorageService } from '../services/storage';

export class BeanKeys {
  static readonly DATA: string = 'beanData';
  static readonly REVISION: string = 'beanRevision';
}

/**
 * 豆仓 ViewModel。
 *
 * 编码格式（持久化与 AppStorage 共用）：
 * - 基础 16 个字段 + 扩展字段（当前共 29 个），用 `|` 分隔；记录之间用 `;` 分隔；
 * - 新增字段只能追加在尾部；解码按长度取缺省值 0/空，兼容旧记录；
 * - 文本字段经 encodeURIComponent，因此 `|` / `;` / `,` 不会破坏结构；
 * - 数组字段（处理法、风味）内部用 `,` 连接。
 */
export class BeanVM {
  private static readonly BASE_FIELD_COUNT: number = 16;

  static init(): void {
    if (AppStorage.get<string>(BeanKeys.DATA) === undefined) {
      AppStorage.setOrCreate(BeanKeys.DATA, '');
    }
    if (AppStorage.get<number>(BeanKeys.REVISION) === undefined) {
      AppStorage.setOrCreate(BeanKeys.REVISION, 0);
    }
  }

  static async load(): Promise<void> {
    const stored: string | null = await StorageService.loadBeans();
    if (stored !== null) {
      AppStorage.setOrCreate(BeanKeys.DATA, stored);
    }
  }

  static restore(encoded: string): void {
    AppStorage.setOrCreate(BeanKeys.DATA, encoded);
  }

  private static raw(): string {
    const value: string | undefined = AppStorage.get<string>(BeanKeys.DATA);
    return value === undefined ? '' : value;
  }

  private static encodeText(value: string): string {
    return encodeURIComponent(value);
  }

  private static decodeText(value: string): string {
    try {
      return decodeURIComponent(value);
    } catch (error) {
      return value;
    }
  }

  private static numberOr(value: string, fallback: number): number {
    const parsed: number = Number(value);
    return Number.isNaN(parsed) ? fallback : parsed;
  }

  private static encodeNumbers(values: number[]): string {
    const parts: string[] = [];
    for (let index = 0; index < values.length; index++) {
      parts.push(values[index].toString());
    }
    return parts.join(',');
  }

  private static decodeNumbers(value: string): number[] {
    const result: number[] = [];
    if (value.length === 0) {
      return result;
    }
    const parts: string[] = value.split(',');
    for (let index = 0; index < parts.length; index++) {
      const parsed: number = Number(parts[index]);
      if (!Number.isNaN(parsed)) {
        result.push(parsed);
      }
    }
    return result;
  }

  private static encodeStrings(values: string[]): string {
    const parts: string[] = [];
    for (let index = 0; index < values.length; index++) {
      parts.push(BeanVM.encodeText(values[index]));
    }
    return parts.join(',');
  }

  private static decodeStrings(value: string): string[] {
    const result: string[] = [];
    if (value.length === 0) {
      return result;
    }
    const parts: string[] = value.split(',');
    for (let index = 0; index < parts.length; index++) {
      const decoded: string = BeanVM.decodeText(parts[index]).trim();
      if (decoded.length > 0) {
        result.push(decoded);
      }
    }
    return result;
  }

  private static encodeEvents(events: StorageEvent[]): string {
    const parts: string[] = [];
    for (let index = 0; index < events.length; index++) {
      const event: StorageEvent = events[index];
      parts.push(`${event.at}|${event.opened ? '1' : '0'}|${event.refrigerated ? '1' : '0'}`);
    }
    return BeanVM.encodeText(parts.join(';'));
  }

  private static decodeEvents(value: string): StorageEvent[] {
    const events: StorageEvent[] = [];
    const raw: string = BeanVM.decodeText(value);
    if (raw.length === 0) {
      return events;
    }
    const records: string[] = raw.split(';');
    for (let index = 0; index < records.length; index++) {
      const fields: string[] = records[index].split('|');
      if (fields.length >= 3) {
        events.push(new StorageEvent(fields[0], fields[1] === '1', fields[2] === '1'));
      }
    }
    return events;
  }

  private static encodeList(list: Bean[]): string {
    const records: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const bean: Bean = list[index];
      const fields: string[] = [
        BeanVM.encodeText(bean.id),
        BeanVM.encodeText(bean.name),
        bean.grams.toString(),
        bean.price.toString(),
        BeanVM.encodeText(bean.origin),
        bean.roast.toString(),
        BeanVM.encodeText(bean.estate),
        BeanVM.encodeNumbers(bean.processes),
        BeanVM.encodeText(bean.variety),
        BeanVM.encodeText(bean.altitude),
        BeanVM.encodeText(bean.roastDate),
        BeanVM.encodeStrings(bean.flavors),
        bean.category.toString(),
        bean.composition.toString(),
        bean.restDays.toString(),
        bean.peakDays.toString(),
        bean.remainGrams.toString(),
        BeanVM.encodeText(bean.imageUri),
        BeanVM.encodeText(bean.roaster),
        BeanVM.encodeText(bean.blendComponents),
        bean.storageOpened ? '1' : '0',
        bean.storageRefrigerated ? '1' : '0',
        BeanVM.encodeEvents(bean.storageEvents),
        bean.doseGrams.toString(),
        bean.yieldGrams.toString(),
        bean.extractionSeconds.toString(),
        bean.waterTempC.toString(),
        bean.grinderSetting.toString(),
        bean.flowRate.toString()
      ];
      records.push(fields.join('|'));
    }
    return records.join(';');
  }

  private static decodeList(encoded: string): Bean[] {
    const list: Bean[] = [];
    if (encoded.length === 0) {
      return list;
    }
    try {
      const records: string[] = encoded.split(';');
      for (let index = 0; index < records.length; index++) {
        const fields: string[] = records[index].split('|');
        if (fields.length < BeanVM.BASE_FIELD_COUNT) {
          continue;
        }
        const grams: number = Number(fields[2]);
        // 旧数据没有第 17 个字段：剩余克数按整包处理。
        const remainParsed: number = fields.length >= BeanVM.BASE_FIELD_COUNT + 1 ? Number(fields[16]) : grams;
        const remainGrams: number = Number.isNaN(remainParsed) ? grams : remainParsed;
        list.push(new Bean(
          BeanVM.decodeText(fields[0]),
          BeanVM.decodeText(fields[1]),
          grams,
          remainGrams,
          Number(fields[3]),
          BeanVM.decodeText(fields[4]),
          Number(fields[5]),
          BeanVM.decodeText(fields[6]),
          BeanVM.decodeNumbers(fields[7]),
          BeanVM.decodeText(fields[8]),
          BeanVM.decodeText(fields[9]),
          BeanVM.decodeText(fields[10]),
          BeanVM.decodeStrings(fields[11]),
          Number(fields[12]),
          Number(fields[13]),
          Number(fields[14]),
          Number(fields[15]),
          fields.length >= BeanVM.BASE_FIELD_COUNT + 2 ? BeanVM.decodeText(fields[17]) : '',
          fields.length >= BeanVM.BASE_FIELD_COUNT + 3 ? BeanVM.decodeText(fields[18]) : '',
          fields.length >= BeanVM.BASE_FIELD_COUNT + 4 ? BeanVM.decodeText(fields[19]) : '',
          fields.length >= BeanVM.BASE_FIELD_COUNT + 5 ? fields[20] === '1' : false,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 6 ? fields[21] === '1' : false,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 7 ? BeanVM.decodeEvents(fields[22]) : [],
          fields.length >= BeanVM.BASE_FIELD_COUNT + 8 ? BeanVM.numberOr(fields[23], 0) : 0,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 9 ? BeanVM.numberOr(fields[24], 0) : 0,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 10 ? BeanVM.numberOr(fields[25], 0) : 0,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 11 ? BeanVM.numberOr(fields[26], 0) : 0,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 12 ? BeanVM.numberOr(fields[27], 0) : 0,
          fields.length >= BeanVM.BASE_FIELD_COUNT + 13 ? BeanVM.numberOr(fields[28], 0) : 0
        ));
      }
    } catch (error) {
      return [];
    }
    return list;
  }

  static beans(): Bean[] {
    return BeanVM.decodeList(BeanVM.raw());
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

  private static persist(list: Bean[]): void {
    const encoded: string = BeanVM.encodeList(list);
    AppStorage.setOrCreate(BeanKeys.DATA, encoded);
    const revision: number | undefined = AppStorage.get<number>(BeanKeys.REVISION);
    AppStorage.setOrCreate(BeanKeys.REVISION, (revision === undefined ? 0 : revision) + 1);
    StorageService.saveBeans(encoded).catch(() => {
    });
  }

  /** 新增或更新（按 id 匹配），返回 true 表示新建。 */
  static upsert(bean: Bean): boolean {
    const list: Bean[] = BeanVM.beans();
    let created: boolean = true;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === bean.id) {
        list[index] = bean;
        created = false;
        break;
      }
    }
    if (created) {
      list.push(bean);
    }
    BeanVM.persist(list);
    return created;
  }

  static remove(beanId: string): boolean {
    const list: Bean[] = BeanVM.beans();
    const next: Bean[] = [];
    let removed: boolean = false;
    for (let index = 0; index < list.length; index++) {
      if (list[index].id === beanId) {
        removed = true;
      } else {
        next.push(list[index]);
      }
    }
    if (removed) {
      BeanVM.persist(next);
    }
    return removed;
  }

  /** 新建记录的 id。 */
  static newId(): string {
    return `${Date.now()}`;
  }

  /** 新建咖啡记录后扣减剩余克数（不足时扣到 0）。 */
  static deduct(beanId: string, grams: number): boolean {
    if (beanId.length === 0 || grams <= 0) {
      return false;
    }
    const list: Bean[] = BeanVM.beans();
    for (let index = 0; index < list.length; index++) {
      const bean: Bean = list[index];
      if (bean.id === beanId) {
        const remain: number = Math.max(0, BeanRules.remainOf(bean) - grams);
        list[index] = BeanVM.withRemain(bean, remain);
        BeanVM.persist(list);
        return true;
      }
    }
    return false;
  }

  /** 删除咖啡记录时退回剩余克数（不超过整包克数）。 */
  static restoreRemain(beanId: string, grams: number): boolean {
    if (beanId.length === 0 || grams <= 0) {
      return false;
    }
    const list: Bean[] = BeanVM.beans();
    for (let index = 0; index < list.length; index++) {
      const bean: Bean = list[index];
      if (bean.id === beanId) {
        const remain: number = Math.min(bean.grams, BeanRules.remainOf(bean) + grams);
        list[index] = BeanVM.withRemain(bean, remain);
        BeanVM.persist(list);
        return true;
      }
    }
    return false;
  }

  /** 只改剩余克数时完整复制其他字段，避免扩字段后扣减/退回丢失参数。 */
  private static withRemain(bean: Bean, remain: number): Bean {
    return new Bean(bean.id, bean.name, bean.grams, remain, bean.price, bean.origin,
      bean.roast, bean.estate, bean.processes, bean.variety, bean.altitude, bean.roastDate,
      bean.flavors, bean.category, bean.composition, bean.restDays, bean.peakDays, bean.imageUri,
      bean.roaster, bean.blendComponents, bean.storageOpened, bean.storageRefrigerated,
      bean.storageEvents, bean.doseGrams, bean.yieldGrams, bean.extractionSeconds,
      bean.waterTempC, bean.grinderSetting, bean.flowRate);
  }

  static totalCount(): number {
    return BeanVM.beans().length;
  }
}

