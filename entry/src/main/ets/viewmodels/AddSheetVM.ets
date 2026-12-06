/** 底部加号打开的添加面板类型。 */
export class AddSheetMode {
  static readonly NONE: number = 0;
  static readonly MENU: number = 1;
  static readonly DEVICE: number = 2;

}

export class AddSheetKeys {
  static readonly MODE: string = 'addSheetMode';

}

/**
 * 全局添加面板：底部加号菜单 + 设备页的添加设备卡片。
 *
 * 用 AppStorage 承载打开状态，Index 负责渲染唯一的自定义底部卡片；
 * 咖啡豆 / 咖啡记录改为二级页面，不再经过这里。
 */
export class AddSheetVM {
  static init(): void {
    if (AppStorage.get<number>(AddSheetKeys.MODE) === undefined) {
      AppStorage.setOrCreate(AddSheetKeys.MODE, AddSheetMode.NONE);
    }
  }

  static mode(): number {
    const value: number | undefined = AppStorage.get<number>(AddSheetKeys.MODE);
    return value === undefined ? AddSheetMode.NONE : value;
  }

  static openMenu(): void {
    AppStorage.setOrCreate(AddSheetKeys.MODE, AddSheetMode.MENU);
  }

  static openDevice(): void {
    AppStorage.setOrCreate(AddSheetKeys.MODE, AddSheetMode.DEVICE);
  }

  static close(): void {
    AppStorage.setOrCreate(AddSheetKeys.MODE, AddSheetMode.NONE);
  }
}
