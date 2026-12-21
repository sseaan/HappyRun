// Node 20+，TSC 可指定本地 tsc 路径（含 npx）。直接执行 node tests/library/form.cjs。
// 表单领域纯规则用例：数值显示/解析、金额精度保真、剂量余量、容量单位与天数校验。
'use strict';
const assert = require('node:assert/strict');
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const { createRequire } = require('node:module');
const os = require('node:os');
const path = require('node:path');
const { test, after } = require('node:test');

const root = path.resolve(__dirname, '../../entry/src/main/ets');
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'happyrun-library-form-'));
const load = createRequire(path.join(dir, 'form.cjs'));

function prepare() {
  const files = [];
  function copy(source) {
    const target = source.replace(/\.ets$/, '.ts');
    const full = path.join(dir, target);
    fs.mkdirSync(path.dirname(full), { recursive: true });
    // 仅跳过临时副本的 ArkTS 平台类型检查，兼容 DevEco 自带的 TS 4.9。
    fs.writeFileSync(full, '// @ts-nocheck\n' + fs.readFileSync(path.join(root, source), 'utf8'));
    files.push(target);
  }
  copy('domain/library-form.ts');
  copy('domain/bean.ts');
  copy('domain/coffee-log.ts');

  const compiler = process.env.TSC || 'tsc';
  const args = compiler === 'npx' ? ['--yes', '--package=typescript@5', 'tsc'] : [];
  execFileSync(compiler, [...args, '--target', 'es2020', '--module', 'commonjs',
    '--skipLibCheck', ...files], { cwd: dir, stdio: 'inherit' });
}

const cleanup = () => fs.rmSync(dir, { recursive: true, force: true });
try { prepare(); } catch (error) { cleanup(); throw error; }
after(cleanup);

const {
  AmountStatus,
  BeanDayKind,
  BeanFormRules,
  CoffeeIntakeKind,
  CoffeeLogFormRules,
  FormNumber,
  VolumeDraft,
  remainingAfter,
  validateAmount
} = load('./domain/library-form');
const { VolumeUnit, CoffeeLogRules } = load('./domain/coffee-log');
const { Bean, BeanAmount } = load('./domain/bean');

function beanOf(id, grams, remainGrams, doseGrams) {
  return new Bean(
    id, id, grams, remainGrams, 0, '', 0, '', [], '', '', '2026-01-01', [], 0, 0, 14, 30,
    '', '', '', false, false, [], doseGrams === undefined ? 0 : doseGrams, 0, 0, 0, 0, 0
  );
}

test('数值显示与解析保留 18.5 / 19.995 / 0.9 精度', () => {
  assert.equal(FormNumber.amountText(18.5), '18.5');
  assert.equal(FormNumber.amountText(0.9), '0.9');
  assert.equal(FormNumber.amountText(0.30000000000000004), '0.3');
  assert.equal(FormNumber.amountText(19.995), '19.995');
  assert.equal(FormNumber.optionalAmountText(0), '');
  assert.equal(FormNumber.optionalAmountText(-1), '');
  assert.equal(FormNumber.optionalAmountText(Number.NaN), '');
  assert.equal(FormNumber.optionalAmountText(0.9), '0.9');

  assert.equal(FormNumber.parseAmount('18.5'), 18.5);
  assert.equal(FormNumber.parseAmount('0.9'), 0.9);
  assert.equal(FormNumber.parseAmount('19.995'), 19.995);
  assert.equal(FormNumber.parseAmount(' -1'), 0);
  assert.equal(FormNumber.parseAmount('abc'), 0);
  assert.equal(FormNumber.parseAmount(''), 0);
  assert.equal(FormNumber.parseAmount('Infinity'), 0);
  assert.equal(FormNumber.parseNumber('-19.995'), -19.995);
  assert.equal(FormNumber.parseNumber('1.005'), 1.005);
  assert.equal(FormNumber.sanitizeDecimalInput('12,3。4x'), '12.34');
  assert.equal(FormNumber.sanitizeDecimalInput('.5'), '0.5');
  assert.equal(FormNumber.sanitizeDecimalInput('1.2.3'), '1.23');
});

test('金额不按分舍入，19.995 / 1.005 原值保真，仅克价固定两位', () => {
  assert.equal(FormNumber.moneyText(19.995), '19.995');
  assert.equal(FormNumber.optionalMoneyText(19.995), '19.995');
  assert.equal(FormNumber.moneyText(1.005), '1.005');
  assert.equal(FormNumber.optionalMoneyText(1.005), '1.005');
  assert.equal(FormNumber.optionalMoneyText(0), '');
  assert.equal(FormNumber.optionalMoneyText(-1), '');

  // 备注单改：只读回填再保存不得改写原金额。
  const logCost = 19.995;
  const costText = FormNumber.optionalMoneyText(logCost);
  assert.equal(costText, '19.995');
  assert.equal(FormNumber.parseAmount(costText), logCost);

  const beanPrice = 1.005;
  const priceText = FormNumber.optionalMoneyText(beanPrice);
  assert.equal(priceText, '1.005');
  assert.equal(FormNumber.parseNumber(priceText), beanPrice);

  // 只有克价展示固定两位小数。
  assert.equal(BeanFormRules.pricePerGramText(200, 19.995), '0.10');
  assert.equal(BeanFormRules.pricePerGramText(100, 1.005), '0.01');
  assert.equal(BeanFormRules.pricePerGramText(0, 19.995), '0.00');
});

test('豆子累计减少与剩余克数：0.9 / 19.995 及超额归零', () => {
  const bean = beanOf('b1', 200, 180.005);
  assert.equal(BeanFormRules.consumedOf(bean), 19.995);
  assert.equal(FormNumber.optionalAmountText(BeanFormRules.consumedOf(bean)), '19.995');
  assert.equal(BeanFormRules.remainFrom(200, '19.995'), 180.005);
  assert.equal(BeanFormRules.remainFrom(18.5, '17.6'), 0.9);
  assert.equal(FormNumber.amountText(BeanFormRules.remainFrom(18.5, '17.6')), '0.9');
  assert.equal(BeanFormRules.remainFrom(100, '150'), 0);
  assert.equal(BeanFormRules.remainFrom(100, ''), 100);
  assert.equal(BeanFormRules.remainFrom(100, 'abc'), 100);
});

test('剂量余量保留 18.5 / 0.9，同豆编辑退回并按剩余截断', () => {
  const normal = beanOf('A', 200, 81.5, 0);
  assert.equal(
    CoffeeLogFormRules.availableRemain(normal, true, 'A', 18.5), 100);
  assert.equal(
    CoffeeLogFormRules.suggestedDose(normal, true, 'A', 18.5), 18.5);
  assert.equal(
    FormNumber.amountText(CoffeeLogFormRules.suggestedDose(normal, true, 'A', 18.5)),
    '18.5');

  // 该豆萃取参数豆重为 18.5，新建记录不能圆整为 19。
  const withDose = beanOf('B', 200, 100, 18.5);
  assert.equal(
    CoffeeLogFormRules.suggestedDose(withDose, false, '', 0), 18.5);

  // 剩余 0.9 时默认 18g 必须被截到 0.9，编辑同豆退回后剩 0.9。
  const low = beanOf('C', 18.5, 0.9, 0);
  assert.equal(CoffeeLogFormRules.suggestedDose(low, false, '', 0), 0.9);
  assert.equal(remainingAfter(19.4, 18.5), 0.9);
  assert.equal(remainingAfter(0.9, 1.5), 0);

  // 换豆不退回原豆，不同配方的原豆量不参与新豆可用余量。
  assert.equal(CoffeeLogFormRules.availableRemain(low, true, 'A', 18.5), 0.9);
});

test('剂量超额、零值、1e-7 与刻度边界校验', () => {
  assert.equal(validateAmount(18.5, 18.5), AmountStatus.VALID);
  assert.equal(validateAmount(0.9, 0.9), AmountStatus.VALID);
  assert.equal(validateAmount(0.900001, 0.9), AmountStatus.EXCEEDS);
  assert.equal(validateAmount(19, 18.5), AmountStatus.EXCEEDS);
  assert.equal(validateAmount(0, 18.5), AmountStatus.REQUIRED);
  assert.equal(validateAmount(-1, 18.5), AmountStatus.REQUIRED);
  assert.equal(validateAmount(Number.NaN, 18.5), AmountStatus.REQUIRED);
  // 低于 1e-6 刻度无法入库，表单必须同样拒绝。
  assert.equal(validateAmount(0.0000001, 100), AmountStatus.REQUIRED);
  assert.equal(validateAmount(0.0000004, 100), AmountStatus.REQUIRED);
  assert.equal(validateAmount(0.000001, 100), AmountStatus.VALID);
  // 刻度边界内四舍五入后与入库一致。
  assert.equal(validateAmount(18.5000004, 18.5), AmountStatus.VALID);
  assert.equal(validateAmount(18.5000006, 18.5), AmountStatus.EXCEEDS);
  assert.equal(validateAmount(18.4999996, 18.5), AmountStatus.VALID);
});

test('BeanAmount 0.9 浮点、边界预览与扣退一致', () => {
  assert.equal(BeanAmount.SCALE, 1000000);
  assert.equal(BeanAmount.add(0.1, 0.2), 0.3);
  assert.equal(BeanAmount.subtract(0.3, 0.1), 0.2);
  assert.equal(BeanAmount.add(0.9, 18.5), 19.4);
  assert.equal(BeanAmount.isPositive(0.0000001), false);
  assert.equal(BeanAmount.isPositive(0.000001), true);
  assert.equal(BeanAmount.compare(0.9, 0.9), 0);

  // 实时扣除预览与 LibraryVM 的刻度扣减一致。
  assert.equal(remainingAfter(19.4, 18.5), 0.9);
  assert.equal(remainingAfter(0.9, 0.9), 0);
  assert.equal(remainingAfter(18.5, 18.5000004), 0);
  assert.equal(remainingAfter(18.5, 18.4999996), 0);
  assert.equal(remainingAfter(0.9, 1.5), 0);
  assert.equal(remainingAfter(Number.POSITIVE_INFINITY, 1), 0);

  // 编辑同豆退回预览：与 refundBean 的 add + 整包封顶一致。
  const refundBean = beanOf('R', 19.4, 0.9, 0);
  const available = CoffeeLogFormRules.availableRemain(refundBean, true, 'R', 18.5);
  assert.equal(available, 19.4);
  assert.equal(CoffeeLogFormRules.suggestedDose(refundBean, true, 'R', 18.5), 18.5);
  assert.equal(remainingAfter(available, 18.5), 0.9);

  const capBean = beanOf('R2', 19.995, 0.9, 0);
  assert.equal(CoffeeLogFormRules.availableRemain(capBean, true, 'R2', 19.5), 19.995);
  // 1e-7 的历史豆量不触发退还，与 VM 的 oldDose 有效性一致。
  const tinyBean = beanOf('T', 100, 0.9, 0);
  assert.equal(CoffeeLogFormRules.availableRemain(tinyBean, true, 'T', 0.0000001), 0.9);
});

test('300ml 多次切换 ml/oz 保真，手改后才重新换算', () => {
  let draft = VolumeDraft.stored(300, VolumeUnit.ML);
  assert.equal(draft.text, '300');
  assert.equal(draft.effectiveMl(), 300);
  assert.equal(draft.dirty, false);

  for (let round = 0; round < 4; round++) {
    draft = draft.withUnit(VolumeUnit.OZ);
    assert.equal(draft.text, `${CoffeeLogRules.toDisplayVolume(300, VolumeUnit.OZ)}`);
    assert.equal(draft.dirty, false);
    assert.equal(draft.effectiveMl(), 300);

    draft = draft.withUnit(VolumeUnit.ML);
    assert.equal(draft.text, '300');
    assert.equal(draft.dirty, false);
    assert.equal(draft.effectiveMl(), 300);
  }

  // 旧数据单位是 oz 时，未改数字切换回 ml 仍保留原始 300ml，而不是 10.1oz→299ml。
  const storedOz = VolumeDraft.stored(300, VolumeUnit.OZ);
  assert.equal(storedOz.text, '10.1');
  assert.equal(storedOz.withText('10.1').dirty, false);
  const backToMl = storedOz.withText('10.1').withUnit(VolumeUnit.ML);
  assert.equal(backToMl.text, '300');
  assert.equal(backToMl.effectiveMl(), 300);

  // 用户手改 oz 数字后才按新值换算回 ml，再切回 oz 保持同一原始 ml。
  const edited = draft.withUnit(VolumeUnit.OZ).withText('10.2');
  assert.equal(edited.dirty, true);
  assert.equal(edited.effectiveMl(), 302);
  const editedMl = edited.withUnit(VolumeUnit.ML);
  assert.equal(editedMl.text, '302');
  assert.equal(editedMl.effectiveMl(), 302);
  assert.equal(editedMl.withUnit(VolumeUnit.OZ).text, '10.2');
  assert.equal(edited.withText('').effectiveMl(), 0);

  // 非有限输入拒绝换算为 Infinity。
  assert.equal(VolumeDraft.stored(300, VolumeUnit.ML).withText('Infinity').dirty, true);
  assert.equal(VolumeDraft.stored(300, VolumeUnit.ML).withText('Infinity').effectiveMl(), 0);
  assert.equal(VolumeDraft.stored(300, VolumeUnit.ML).withText('1e309').effectiveMl(), 0);
  assert.equal(VolumeDraft.stored(Number.POSITIVE_INFINITY, VolumeUnit.OZ).effectiveMl(), 0);
});

test('养豆 / 赏味天数边界与海拔、萃取参数展示规则', () => {
  assert.equal(BeanFormRules.clampRestDays(Number.NaN), 14);
  assert.equal(BeanFormRules.clampRestDays(-1), 0);
  assert.equal(BeanFormRules.clampRestDays(200), 120);
  assert.equal(BeanFormRules.clampPeakDays(Number.NaN), 30);
  assert.equal(BeanFormRules.clampPeakDays(0), 1);
  assert.equal(BeanFormRules.clampPeakDays(999), 365);

  assert.equal(BeanFormRules.canStepDay(BeanDayKind.REST, 0, -1), false);
  assert.equal(BeanFormRules.nextDay(BeanDayKind.REST, 0, -1), 0);
  assert.equal(BeanFormRules.canStepDay(BeanDayKind.REST, 14, 1), true);
  assert.equal(BeanFormRules.nextDay(BeanDayKind.REST, 14, 1), 15);
  assert.equal(BeanFormRules.canStepDay(BeanDayKind.PEAK, 365, 1), false);
  assert.equal(BeanFormRules.nextDay(BeanDayKind.PEAK, 365, 1), 365);

  assert.equal(BeanFormRules.altitudeText('1900'), '1900 m');
  assert.equal(BeanFormRules.altitudeText('1200~1900'), '1200~1900 m');
  assert.equal(BeanFormRules.altitudeText('1900 m'), '1900 m');
  assert.equal(BeanFormRules.altitudeText(''), '—');
  assert.equal(BeanFormRules.extractionText(0), '—');
  assert.equal(BeanFormRules.extractionText(18.5), '18.5');
  assert.equal(BeanFormRules.extractionText(2.4), '2.4');
});

test('摄入数值夹紧与步进规则保持既有语义', () => {
  const caffeine = CoffeeIntakeKind.CAFFEINE;
  const sugar = CoffeeIntakeKind.SUGAR;
  const calories = CoffeeIntakeKind.CALORIES;
  assert.equal(CoffeeLogFormRules.clampIntake(caffeine, 500), 400);
  assert.equal(CoffeeLogFormRules.clampIntake(caffeine, -5), 0);
  assert.ok(Number.isNaN(CoffeeLogFormRules.clampIntake(caffeine, Number.NaN)));
  assert.equal(CoffeeLogFormRules.clampIntake(caffeine, 77.6), 78);
  assert.equal(CoffeeLogFormRules.clampIntake(sugar, 99), 50);
  assert.equal(CoffeeLogFormRules.clampIntake(calories, 999), 500);
  assert.equal(CoffeeLogFormRules.intakeStep(caffeine), 15);
  assert.equal(CoffeeLogFormRules.intakeStep(sugar), 5);
  assert.equal(CoffeeLogFormRules.intakeStep(calories), 25);
  assert.equal(CoffeeLogFormRules.canStepIntake(caffeine, 400, 15), false);
  assert.equal(CoffeeLogFormRules.canStepIntake(caffeine, 0, -15), false);
  assert.equal(CoffeeLogFormRules.canStepIntake(sugar, 50, 5), false);
  assert.equal(CoffeeLogFormRules.intakePresets(caffeine), CoffeeLogRules.CAFFEINE_PRESETS);
  assert.equal(CoffeeLogFormRules.intakePresets(sugar), CoffeeLogRules.SUGAR_PRESETS);
  assert.equal(CoffeeLogFormRules.intakePresets(calories), CoffeeLogRules.CALORIE_PRESETS);
});
