import {
  Bean,
  BeanCategory,
  BeanComposition,
  BeanRules,
  ProcessType,
  RoastLevel,
  StorageEvent
} from './bean';
import {
  CoffeeCategory,
  CoffeeLog,
  CoffeeLogRules,
  DrinkTemperature,
  VolumeUnit
} from './coffee-log';

/**
 * 编码解析公共规则。
 *
 * 严格模式：结构、转义、数值不合法时直接抛错，调用方不得用空数组覆盖历史数据。
 */
class CodecRules {
  static encodeText(value: string): string {
    return encodeURIComponent(value);
  }

  /** 坏转义直接抛出 URIError，不再回退原始文本。 */
  static decodeText(value: string): string {
    return decodeURIComponent(value);
  }

  /** 仅接受十进制数字文本（允许符号、小数与科学计数法），拒绝空串/空白/十六进制/NaN 等。 */
  private static isDecimalText(value: string): boolean {
    return /^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?$/.test(value);
  }

  static parseNumber(value: string, label: string): number {
    if (!CodecRules.isDecimalText(value)) {
      throw new Error(`invalid number: ${label}`);
    }
    const parsed: number = Number(value);
    if (!Number.isFinite(parsed)) {
      throw new Error(`invalid number: ${label}`);
    }
    return parsed;
  }

  static parseInteger(value: string, label: string): number {
    const parsed: number = CodecRules.parseNumber(value, label);
    if (!Number.isInteger(parsed)) {
      throw new Error(`invalid integer: ${label}`);
    }
    return parsed;
  }

  static parseBoolean(value: string, label: string): boolean {
    if (value === '1') {
      return true;
    }
    if (value === '0') {
      return false;
    }
    throw new Error(`invalid boolean: ${label}`);
  }

  static parseIntegerRange(value: string, min: number, max: number, label: string): number {
    const parsed: number = CodecRules.parseInteger(value, label);
    if (parsed < min || parsed > max) {
      throw new Error(`integer out of range: ${label}`);
    }
    return parsed;
  }

  static parseNonNegative(value: string, label: string): number {
    const parsed: number = CodecRules.parseNumber(value, label);
    if (parsed < 0) {
      throw new Error(`negative number: ${label}`);
    }
    return parsed;
  }

  static parsePositive(value: string, label: string): number {
    const parsed: number = CodecRules.parseNumber(value, label);
    if (parsed <= 0) {
      throw new Error(`non-positive number: ${label}`);
    }
    return parsed;
  }

  static requireNonEmptyId(id: string, label: string, seenIds: Set<string>): void {
    if (id.trim().length === 0) {
      throw new Error(`empty id: ${label}`);
    }
    if (seenIds.has(id)) {
      throw new Error(`duplicate id: ${label}`);
    }
    seenIds.add(id);
  }
}

/**
 * 豆仓记录编解码。
 *
 * 编码格式与原 BeanVM 完全一致：字段顺序不变，`|` 分隔字段、`;` 分隔记录，
 * 文本经 encodeURIComponent，处理法/风味内部用 `,`。
 * 解码支持 16–29 字段的旧记录，拒绝其它长度、残缺结构、坏转义、非法数值与坏子记录。
 */
export class BeanCodec {
  private static readonly BASE_FIELD_COUNT: number = 16;
  private static readonly MAX_FIELD_COUNT: number = 29;

  private static encodeNumbers(values: number[]): string {
    const parts: string[] = [];
    for (let index = 0; index < values.length; index++) {
      parts.push(values[index].toString());
    }
    return parts.join(',');
  }

  private static encodeStrings(values: string[]): string {
    const parts: string[] = [];
    for (let index = 0; index < values.length; index++) {
      parts.push(CodecRules.encodeText(values[index]));
    }
    return parts.join(',');
  }

  private static encodeEvents(events: StorageEvent[]): string {
    const parts: string[] = [];
    for (let index = 0; index < events.length; index++) {
      const event: StorageEvent = events[index];
      parts.push(`${event.at}|${event.opened ? '1' : '0'}|${event.refrigerated ? '1' : '0'}`);
    }
    return CodecRules.encodeText(parts.join(';'));
  }

  static encodeList(list: Bean[]): string {
    const records: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const bean: Bean = list[index];
      const fields: string[] = [
        CodecRules.encodeText(bean.id),
        CodecRules.encodeText(bean.name),
        bean.grams.toString(),
        bean.price.toString(),
        CodecRules.encodeText(bean.origin),
        bean.roast.toString(),
        CodecRules.encodeText(bean.estate),
        BeanCodec.encodeNumbers(bean.processes),
        CodecRules.encodeText(bean.variety),
        CodecRules.encodeText(bean.altitude),
        CodecRules.encodeText(bean.roastDate),
        BeanCodec.encodeStrings(bean.flavors),
        bean.category.toString(),
        bean.composition.toString(),
        bean.restDays.toString(),
        bean.peakDays.toString(),
        bean.remainGrams.toString(),
        CodecRules.encodeText(bean.imageUri),
        CodecRules.encodeText(bean.roaster),
        CodecRules.encodeText(bean.blendComponents),
        bean.storageOpened ? '1' : '0',
        bean.storageRefrigerated ? '1' : '0',
        BeanCodec.encodeEvents(bean.storageEvents),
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

  private static decodeProcesses(value: string, recordIndex: number): number[] {
    const result: number[] = [];
    if (value.length === 0) {
      return result;
    }
    const parts: string[] = value.split(',');
    for (let index = 0; index < parts.length; index++) {
      if (parts[index].length === 0) {
        throw new Error(`bean ${recordIndex}: malformed processes`);
      }
      const parsed: number = CodecRules.parseIntegerRange(parts[index],
        ProcessType.WASHED, ProcessType.OTHER, `bean ${recordIndex} processes`);
      result.push(parsed);
    }
    return result;
  }

  private static decodeFlavors(value: string, recordIndex: number): string[] {
    const result: string[] = [];
    if (value.length === 0) {
      return result;
    }
    const parts: string[] = value.split(',');
    for (let index = 0; index < parts.length; index++) {
      if (parts[index].length === 0) {
        throw new Error(`bean ${recordIndex}: malformed flavors`);
      }
      const decoded: string = CodecRules.decodeText(parts[index]).trim();
      if (decoded.length === 0) {
        throw new Error(`bean ${recordIndex}: empty flavor`);
      }
      result.push(decoded);
    }
    return result;
  }

  private static decodeEvents(value: string, recordIndex: number): StorageEvent[] {
    const events: StorageEvent[] = [];
    const raw: string = CodecRules.decodeText(value);
    if (raw.length === 0) {
      return events;
    }
    const records: string[] = raw.split(';');
    for (let index = 0; index < records.length; index++) {
      const record: string = records[index];
      if (record.length === 0) {
        throw new Error(`bean ${recordIndex}: malformed storage event`);
      }
      const fields: string[] = record.split('|');
      if (fields.length !== 3 || fields[0].trim().length === 0) {
        throw new Error(`bean ${recordIndex}: malformed storage event`);
      }
      const opened: boolean = CodecRules.parseBoolean(fields[1],
        `bean ${recordIndex} storage event opened`);
      const refrigerated: boolean = CodecRules.parseBoolean(fields[2],
        `bean ${recordIndex} storage event refrigerated`);
      events.push(new StorageEvent(fields[0], opened, refrigerated));
    }
    return events;
  }

  private static decodeRecord(fields: string[], recordIndex: number, seenIds: Set<string>): Bean {
    const id: string = CodecRules.decodeText(fields[0]);
    CodecRules.requireNonEmptyId(id, `bean ${recordIndex}`, seenIds);
    const name: string = CodecRules.decodeText(fields[1]);
    const grams: number = CodecRules.parsePositive(fields[2], `bean ${recordIndex} grams`);
    const price: number = CodecRules.parseNonNegative(fields[3], `bean ${recordIndex} price`);
    const origin: string = CodecRules.decodeText(fields[4]);
    const roast: number = CodecRules.parseIntegerRange(fields[5],
      RoastLevel.ULTRA_LIGHT, RoastLevel.DARK, `bean ${recordIndex} roast`);
    const estate: string = CodecRules.decodeText(fields[6]);
    const processes: number[] = BeanCodec.decodeProcesses(fields[7], recordIndex);
    const variety: string = CodecRules.decodeText(fields[8]);
    const altitude: string = CodecRules.decodeText(fields[9]);
    const roastDate: string = CodecRules.decodeText(fields[10]);
    const flavors: string[] = BeanCodec.decodeFlavors(fields[11], recordIndex);
    const category: number = CodecRules.parseIntegerRange(fields[12],
      BeanCategory.POUR_OVER, BeanCategory.ESPRESSO, `bean ${recordIndex} category`);
    const composition: number = CodecRules.parseIntegerRange(fields[13],
      BeanComposition.SOE, BeanComposition.BLEND, `bean ${recordIndex} composition`);
    const restDays: number = CodecRules.parseIntegerRange(fields[14],
      BeanRules.REST_DAYS_MIN, BeanRules.REST_DAYS_MAX, `bean ${recordIndex} restDays`);
    const peakDays: number = CodecRules.parseIntegerRange(fields[15],
      BeanRules.PEAK_DAYS_MIN, BeanRules.PEAK_DAYS_MAX, `bean ${recordIndex} peakDays`);
    let remainGrams: number = grams;
    if (fields.length > BeanCodec.BASE_FIELD_COUNT) {
      remainGrams = CodecRules.parseNumber(fields[16], `bean ${recordIndex} remainGrams`);
      if (remainGrams < 0 || remainGrams > grams) {
        throw new Error(`bean ${recordIndex}: remainGrams out of range`);
      }
    }
    const imageUri: string = fields.length >= 18 ? CodecRules.decodeText(fields[17]) : '';
    const roaster: string = fields.length >= 19 ? CodecRules.decodeText(fields[18]) : '';
    const blendComponents: string = fields.length >= 20 ? CodecRules.decodeText(fields[19]) : '';
    const storageOpened: boolean = fields.length >= 21
      ? CodecRules.parseBoolean(fields[20], `bean ${recordIndex} storageOpened`) : false;
    const storageRefrigerated: boolean = fields.length >= 22
      ? CodecRules.parseBoolean(fields[21], `bean ${recordIndex} storageRefrigerated`) : false;
    const storageEvents: StorageEvent[] = fields.length >= 23
      ? BeanCodec.decodeEvents(fields[22], recordIndex) : [];
    const doseGrams: number = fields.length >= 24
      ? CodecRules.parseNonNegative(fields[23], `bean ${recordIndex} doseGrams`) : 0;
    const yieldGrams: number = fields.length >= 25
      ? CodecRules.parseNonNegative(fields[24], `bean ${recordIndex} yieldGrams`) : 0;
    const extractionSeconds: number = fields.length >= 26
      ? CodecRules.parseNonNegative(fields[25], `bean ${recordIndex} extractionSeconds`) : 0;
    const waterTempC: number = fields.length >= 27
      ? CodecRules.parseNonNegative(fields[26], `bean ${recordIndex} waterTempC`) : 0;
    const grinderSetting: number = fields.length >= 28
      ? CodecRules.parseNonNegative(fields[27], `bean ${recordIndex} grinderSetting`) : 0;
    const flowRate: number = fields.length >= 29
      ? CodecRules.parseNonNegative(fields[28], `bean ${recordIndex} flowRate`) : 0;
    return new Bean(
      id, name, grams, remainGrams, price, origin, roast, estate, processes, variety, altitude,
      roastDate, flavors, category, composition, restDays, peakDays, imageUri, roaster,
      blendComponents, storageOpened, storageRefrigerated, storageEvents, doseGrams, yieldGrams,
      extractionSeconds, waterTempC, grinderSetting, flowRate
    );
  }

  static decodeList(encoded: string): Bean[] {
    const list: Bean[] = [];
    if (encoded.length === 0) {
      return list;
    }
    const seenIds: Set<string> = new Set<string>();
    const records: string[] = encoded.split(';');
    for (let index = 0; index < records.length; index++) {
      const record: string = records[index];
      if (record.length === 0) {
        throw new Error(`bean ${index}: empty record`);
      }
      const fields: string[] = record.split('|');
      if (fields.length < BeanCodec.BASE_FIELD_COUNT ||
        fields.length > BeanCodec.MAX_FIELD_COUNT) {
        throw new Error(`bean ${index}: unsupported field count ${fields.length}`);
      }
      list.push(BeanCodec.decodeRecord(fields, index, seenIds));
    }
    return list;
  }
}

/**
 * 咖啡记录编解码。
 *
 * 编码格式与原 CoffeeLogVM 完全一致：字段顺序不变，`|` 分隔字段、`;` 分隔记录，
 * 文本经 encodeURIComponent。
 * 解码仅接受 8/18/20 字段的旧记录，兼容旧默认值（category=-1、旧枚举 2、空图片等），
 * 拒绝其它长度、残缺结构、坏转义、非法数值与坏子记录。
 */
export class CoffeeLogCodec {
  private static readonly BASE_FIELD_COUNT: number = 8;
  private static readonly FULL_FIELD_COUNT: number = 18;
  private static readonly STICKER_FIELD_COUNT: number = 20;

  static encodeList(list: CoffeeLog[]): string {
    const records: string[] = [];
    for (let index = 0; index < list.length; index++) {
      const log: CoffeeLog = list[index];
      const fields: string[] = [
        CodecRules.encodeText(log.id),
        CodecRules.encodeText(log.date),
        CodecRules.encodeText(log.beanId),
        CodecRules.encodeText(log.beanName),
        log.doseGrams.toString(),
        log.caffeineMg.toString(),
        log.sugarG.toString(),
        log.caloriesKcal.toString(),
        CodecRules.encodeText(log.time),
        CodecRules.encodeText(log.drinkName),
        log.category.toString(),
        log.volumeMl.toString(),
        log.volumeUnit.toString(),
        log.temperature.toString(),
        log.cost.toString(),
        log.rating.toString(),
        CodecRules.encodeText(log.note),
        log.template ? '1' : '0',
        CodecRules.encodeText(log.imageUri),
        log.imageScale.toString()
      ];
      records.push(fields.join('|'));
    }
    return records.join(';');
  }

  private static decodeRecord(fields: string[], recordIndex: number, seenIds: Set<string>): CoffeeLog {
    const id: string = CodecRules.decodeText(fields[0]);
    CodecRules.requireNonEmptyId(id, `coffeeLog ${recordIndex}`, seenIds);
    const date: string = CodecRules.decodeText(fields[1]);
    const beanId: string = CodecRules.decodeText(fields[2]);
    const beanName: string = CodecRules.decodeText(fields[3]);
    const doseGrams: number = CodecRules.parseNonNegative(fields[4],
      `coffeeLog ${recordIndex} doseGrams`);
    const caffeineMg: number = CodecRules.parseNonNegative(fields[5],
      `coffeeLog ${recordIndex} caffeineMg`);
    const sugarG: number = CodecRules.parseNonNegative(fields[6],
      `coffeeLog ${recordIndex} sugarG`);
    const caloriesKcal: number = CodecRules.parseNonNegative(fields[7],
      `coffeeLog ${recordIndex} caloriesKcal`);
    const full: boolean = fields.length >= CoffeeLogCodec.FULL_FIELD_COUNT;
    const sticker: boolean = fields.length >= CoffeeLogCodec.STICKER_FIELD_COUNT;
    const time: string = full ? CodecRules.decodeText(fields[8]) : '';
    const rawDrinkName: string = full ? CodecRules.decodeText(fields[9]) : '';
    const drinkName: string = rawDrinkName.length > 0 ? rawDrinkName : beanName;
    let category: number = -1;
    let volumeMl: number = 0;
    let volumeUnit: number = 0;
    let temperature: number = 0;
    let cost: number = 0;
    let rating: number = 0;
    let note: string = '';
    let template: boolean = false;
    let imageUri: string = '';
    let imageScale: number = 1;
    if (full) {
      category = CodecRules.parseIntegerRange(fields[10], -1,
        CoffeeCategory.SUPER_EXTRACTION, `coffeeLog ${recordIndex} category`);
      volumeMl = CodecRules.parseNonNegative(fields[11], `coffeeLog ${recordIndex} volumeMl`);
      volumeUnit = CodecRules.parseIntegerRange(fields[12],
        VolumeUnit.ML, VolumeUnit.OZ, `coffeeLog ${recordIndex} volumeUnit`);
      temperature = CodecRules.parseIntegerRange(fields[13],
        DrinkTemperature.ICED, DrinkTemperature.HOT, `coffeeLog ${recordIndex} temperature`);
      cost = CodecRules.parseNonNegative(fields[14], `coffeeLog ${recordIndex} cost`);
      rating = CodecRules.parseIntegerRange(fields[15], 0, 5,
        `coffeeLog ${recordIndex} rating`);
      note = CodecRules.decodeText(fields[16]);
      template = CodecRules.parseBoolean(fields[17], `coffeeLog ${recordIndex} template`);
    }
    if (sticker) {
      imageUri = CodecRules.decodeText(fields[18]);
      imageScale = CodecRules.parseNumber(fields[19], `coffeeLog ${recordIndex} imageScale`);
      if (imageScale < CoffeeLogRules.STICKER_SCALE_MIN ||
        imageScale > CoffeeLogRules.STICKER_SCALE_MAX) {
        throw new Error(`coffeeLog ${recordIndex}: imageScale out of range`);
      }
    }
    return new CoffeeLog(id, date, beanId, beanName, doseGrams, caffeineMg, sugarG, caloriesKcal,
      time, drinkName, category, volumeMl, volumeUnit, temperature, cost, rating, note, template,
      imageUri, imageScale);
  }

  static decodeList(encoded: string): CoffeeLog[] {
    const list: CoffeeLog[] = [];
    if (encoded.length === 0) {
      return list;
    }
    const seenIds: Set<string> = new Set<string>();
    const records: string[] = encoded.split(';');
    for (let index = 0; index < records.length; index++) {
      const record: string = records[index];
      if (record.length === 0) {
        throw new Error(`coffeeLog ${index}: empty record`);
      }
      const fields: string[] = record.split('|');
      if (fields.length !== CoffeeLogCodec.BASE_FIELD_COUNT &&
        fields.length !== CoffeeLogCodec.FULL_FIELD_COUNT &&
        fields.length !== CoffeeLogCodec.STICKER_FIELD_COUNT) {
        throw new Error(`coffeeLog ${index}: unsupported field count ${fields.length}`);
      }
      list.push(CoffeeLogCodec.decodeRecord(fields, index, seenIds));
    }
    return list;
  }
}
