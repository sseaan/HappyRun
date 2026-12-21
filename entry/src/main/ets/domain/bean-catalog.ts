import { Bean, BeanRules, BeanStage } from './bean';

/**
 * 豆仓列表的纯逻辑：筛选、排序、熟成计数、卡片短版本键与堆叠展开换算。
 *
 * 不依赖 UI / AppStorage；所有函数不修改入参，方便页面与 Node 测试复用。
 */
export class BeanCatalog {
  static readonly SORT_RECENT: number = 0;
  static readonly SORT_ROAST_DATE: number = 1;
  static readonly SORT_REMAINING: number = 2;

  /** 筛选取值：开封状态 / 拼配 / 烘焙度均为 0 表示不限；烘焙度为 roast + 1。 */
  static matchesFilter(bean: Bean, openedFilter: number, compositionFilter: number,
    roastFilter: number): boolean {
    if (openedFilter === 1 && !bean.storageOpened) {
      return false;
    }
    if (openedFilter === 2 && bean.storageOpened) {
      return false;
    }
    if (compositionFilter === 1 && bean.composition !== 0) {
      return false;
    }
    if (compositionFilter === 2 && bean.composition !== 1) {
      return false;
    }
    if (roastFilter > 0 && bean.roast !== roastFilter - 1) {
      return false;
    }
    return true;
  }

  private static compareBeans(left: Bean, right: Bean, sortMode: number): number {
    if (sortMode === BeanCatalog.SORT_ROAST_DATE) {
      return right.roastDate.localeCompare(left.roastDate);
    }
    if (sortMode === BeanCatalog.SORT_REMAINING) {
      return BeanRules.remainOf(right) - BeanRules.remainOf(left);
    }
    const leftNumber: number = Number(left.id);
    const rightNumber: number = Number(right.id);
    if (!Number.isNaN(leftNumber) && !Number.isNaN(rightNumber)) {
      return rightNumber - leftNumber;
    }
    return right.id.localeCompare(left.id);
  }

  /** 按当前筛选与排序生成新数组（不修改输入数组）。 */
  static select(beans: Bean[], sortMode: number, openedFilter: number,
    compositionFilter: number, roastFilter: number): Bean[] {
    const result: Bean[] = [];
    for (let index = 0; index < beans.length; index++) {
      if (BeanCatalog.matchesFilter(beans[index], openedFilter, compositionFilter, roastFilter)) {
        result.push(beans[index]);
      }
    }
    result.sort((left: Bean, right: Bean): number => {
      return BeanCatalog.compareBeans(left, right, sortMode);
    });
    return result;
  }

  static countReady(beans: Bean[], now: Date): number {
    let count: number = 0;
    for (let index = 0; index < beans.length; index++) {
      if (BeanRules.effectiveStageOf(beans[index], now) === BeanStage.PEAK) {
        count++;
      }
    }
    return count;
  }

  /** 堆叠展开进度 0–1；滚动距离按 160vp 映射，越界夹紧。 */
  static clampProgress(value: number): number {
    if (!Number.isFinite(value)) {
      return 0;
    }
    return Math.max(0, Math.min(1, value));
  }

  static nextStackProgress(progress: number, delta: number, distance: number): number {
    if (!Number.isFinite(delta) || !Number.isFinite(distance) || distance <= 0) {
      return BeanCatalog.clampProgress(progress);
    }
    return BeanCatalog.clampProgress(progress + delta / distance);
  }

  /** 松手吸附阈值：>= 0.5 展开，否则收起。 */
  static stackSnapTarget(progress: number): number {
    return progress >= 0.5 ? 1 : 0;
  }

  /** 行距随进度从叠放行距连续插值到（卡片高 + 间距）。 */
  static stackStepAt(progress: number, collapsedStep: number, expandedStep: number): number {
    return collapsedStep + (expandedStep - collapsedStep) * BeanCatalog.clampProgress(progress);
  }
}


/**
 * 卡片短版本索引：直接复用 BeanCodec 产出的原始行（`;` 分隔，字段已转义）。
 * 原文变化时按 id 对比上一行，只有行内容变化的豆子递增短版本号；
 * 不重新编码字段，也不在渲染时解析/重编码。
 */
export class BeanVersionIndex {
  private lines: Map<string, string> = new Map<string, string>();
  private versions: Map<string, number> = new Map<string, number>();
  private nextVersion: number = 1;

  /** raw 与 beans 顺序一致（BeanCodec 保证）；删除的 id 从索引移除。 */
  update(raw: string, beans: Bean[]): void {
    const rawLines: string[] = raw.length > 0 ? raw.split(';') : [];
    const nextLines: Map<string, string> = new Map<string, string>();
    const nextVersions: Map<string, number> = new Map<string, number>();
    for (let index = 0; index < beans.length; index++) {
      const id: string = beans[index].id;
      const line: string = index < rawLines.length ? rawLines[index] : '';
      const previousLine: string | undefined = this.lines.get(id);
      const previousVersion: number | undefined = this.versions.get(id);
      let version: number = previousVersion === undefined ? 0 : previousVersion;
      if (previousLine === undefined || previousLine !== line || previousVersion === undefined) {
        version = this.nextVersion;
        this.nextVersion++;
      }
      nextLines.set(id, line);
      nextVersions.set(id, version);
    }
    this.lines = nextLines;
    this.versions = nextVersions;
  }

  versionOf(beanId: string): number {
    const version: number | undefined = this.versions.get(beanId);
    return version === undefined ? 0 : version;
  }

  /** ForEach 键：id（长度前缀避免分隔符冲突）+ 短版本 + 日期 + 必要下标。 */
  cardKey(beanId: string, dayKey: string, index: number): string {
    return `${beanId.length}:${beanId}|${this.versionOf(beanId)}|${dayKey}|${index}`;
  }
}
