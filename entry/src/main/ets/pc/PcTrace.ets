// ===========================================================================
//  ★ PCモードの詳細トレース (デバッグビルド専用) ★
// ===========================================================================
//
// 物理キー 1 打ごとに「何が届いて・IME が飲んだか素通ししたか・その後の状態」を、
// 変換 (その場の変換・裏の変換) と確定・入力欄の表示と結び付けて記録する。
// InputLog (ime/InputLog.ets) はソフトキーボードと共通の入力の記録で、物理キーの
// コード・修飾キー・素通しの判断・変換の待ち時間は持っていないので、それを補う。
//
// ---------------------------------------------------------------------------
//  出し方
// ---------------------------------------------------------------------------
//  1 レコード = 1 行の JSON を、目印 SHUNTIPCTRACE を付けて hilog へその場で流す。
//  IME の拡張プロセスのサンドボックスは hdc から読めないため (InputLog と同じ事情)。
//  PC で `node tools/pull_pc_trace.js` を動かしておくと拾って JSONL に保存し、
//  連番 (q) の抜け = hilog の取りこぼしも数える。
//
//  共通の項目: q = 連番 / t = 時刻 (ms) / s = 起動ごとの ID / k = 種類 /
//             kid = その打鍵の番号 (同じ打鍵から出たレコードは同じ kid。後から
//             打鍵ごとに切り分けられる)
//  種類 k: key (物理キーが届いた: 前の状態) / kres (処理の結果: 飲んだか・後の状態・所要時間) /
//          conv (変換: sync = その場、async = 裏、届いたもの) / cands (裏の変換が届いて候補が替わった) /
//          commit (入力欄に確定した文字) / preview (入力欄に出している未確定の文字) /
//          ev (PCモードの入り切り・入力欄の出入り・IME のオンオフなど)
//
//  リリースビルドでは動かない (BuildProfile.DEBUG = InputLog と同じスイッチ)。
//  パスワードなどの欄 (secure) と、欄の種類がまだ分からない間は、文字を残さず長さだけ残す。
//
// ---------------------------------------------------------------------------
//  取り外し方 (トレースが要らなくなったら)
// ---------------------------------------------------------------------------
//  呼び出しはすべて 1 行で、行末に `// [PC-TRACE]` が付いている (import の行も)。
//    grep -rl '\[PC-TRACE\]' entry/src/main/ets | xargs sed -i '/\[PC-TRACE\]/d'
//    rm entry/src/main/ets/pc/PcTrace.ets entry/src/main/ets/pc/ClientProbe.ets tools/pull_pc_trace.js
//  で跡形なく外れる (ほかのコードはこのファイルに依存していない)。
// ===========================================================================

import type { KeyEvent as InputKeyEvent } from '@ohos.multimodalInput.keyEvent';
import { DEBUG_INPUT_LOG } from '../ime/InputLog';

export const PC_TRACE: boolean = DEBUG_INPUT_LOG;

const MARK: string = 'SHUNTIPCTRACE';
// hilog の 1 行の上限 (約 4KB) に収める。候補は前の方だけ
const MAX_CANDS: number = 10;
const MAX_TEXT: number = 200;

// 欄の種類: 0 = まだ分からない (文字を残さない)、1 = 普通、2 = secure (文字を残さない)
const FIELD_UNKNOWN: number = 0;
const FIELD_PLAIN: number = 1;
const FIELD_SECURE: number = 2;

interface TraceState {
  st: string;        // inputState
  md: string;        // inputMode
  rd: string;        // 読み (composingText)
  pd: string;        // 打ちかけのローマ字
  cr: number;        // 読みの中のカーソル (-1 = 末尾)
  ce: number;        // 変換範囲の終わり (0 = 全体)
  cs: string[];      // 候補 (前の方)
  cn: number;        // 候補の数
  si: number;        // 選んでいる候補
  bs: string[];      // 文節の読み
  bt: string[];      // 文節の表記
  bc: number;        // 今の文節
  sp: string;        // pcSoftContent (keyboard / candidate / popup)
}

interface TraceRecord {
  q: number;
  t: number;
  s: string;
  k: string;
  kid: number;
  a?: number;        // key: 0 = cancel, 1 = down, 2 = up
  c?: number;        // key: キーコード
  u?: number;        // key: unicodeChar
  m?: string;        // key: 修飾キー (C=Ctrl A=Alt S=Shift M=Win L=CapsLock N=NumLock)
  dv?: number;       // key: 入力装置の ID
  ok?: boolean;      // kres: IME が飲んだ (false = アプリへ素通し)
  ms?: number;       // kres・conv: 所要時間
  st?: TraceState;   // key: 処理の前 / kres・cands: 処理の後
  w?: string;        // conv: sync / async / hit。commit: 経路。ev: 出来事の名前
  r?: string;        // conv: 読み。commit・preview: 文字
  x?: string[];      // conv: 候補 (前の方)
  d?: string;        // ev: 詳細
  sec?: boolean;     // 文字を伏せた (secure の欄・欄の種類がまだ分からない)
}

export class PcTrace {
  private static seq: number = 0;
  private static session: string = Date.now().toString(36);
  private static lastKid: number = 0;
  private static field: number = FIELD_UNKNOWN;

  // ---- 欄の種類 (InputHandler が secureField を決めたところから) ----

  static fieldStart(): void {
    PcTrace.field = FIELD_UNKNOWN;
  }

  // bundle = 入力欄を持つアプリ (EditorAttribute.bundleName。空のこともある)
  static fieldKind(secure: boolean, bundle: string): void {
    PcTrace.field = secure ? FIELD_SECURE : FIELD_PLAIN;
    PcTrace.ev('field', `${secure ? 'secure' : 'plain'} app=${bundle}`);
  }

  // ---- 物理キー (PcModeController.onKeyEvent) ----

  // 届いた打鍵を記録して、その打鍵の番号 (kid) を返す。kres で同じ番号を渡す
  static key(e: InputKeyEvent): number {
    if (!PC_TRACE) { return 0; }
    PcTrace.lastKid++;
    const rec = PcTrace.base('key');
    rec.a = e.action;
    rec.c = e.key.code;
    rec.u = e.unicodeChar ?? 0;
    rec.m = PcTrace.mods(e);
    rec.dv = e.deviceId;
    rec.st = PcTrace.state();
    PcTrace.emit(rec);
    return PcTrace.lastKid;
  }

  static keyDone(kid: number, consumed: boolean, t0: number): void {
    if (!PC_TRACE) { return; }
    const rec = PcTrace.base('kres');
    rec.kid = kid;
    rec.ok = consumed;
    rec.ms = Date.now() - t0;
    rec.st = PcTrace.state();
    PcTrace.emit(rec);
  }

  // ---- 変換 (AiConverter) ----

  // way: 'sync' = その場の変換、'async' = 裏の変換が届いた、'hit' = 覚えていた結果を使った
  static conv(way: string, kana: string, ms: number, cands: string[]): void {
    if (!PC_TRACE || !PcTrace.pcActive()) { return; }
    const rec = PcTrace.base('conv');
    rec.w = way;
    rec.ms = ms;
    rec.r = PcTrace.text(kana);
    rec.x = PcTrace.hidden() ? [] : cands.slice(0, MAX_CANDS).map((c: string) => c.slice(0, MAX_TEXT));
    PcTrace.emit(rec);
  }

  // 裏の変換が届いて候補の一覧を出し直した後
  static candsRefreshed(): void {
    if (!PC_TRACE || !PcTrace.pcActive()) { return; }
    const rec = PcTrace.base('cands');
    rec.st = PcTrace.state();
    PcTrace.emit(rec);
  }

  // ---- 入力欄 (InputHandler) ----

  static commit(text: string, route: string): void {
    if (!PC_TRACE || !PcTrace.pcActive()) { return; }
    const rec = PcTrace.base('commit');
    rec.w = route;
    rec.r = PcTrace.text(text);
    PcTrace.emit(rec);
  }

  static preview(text: string): void {
    if (!PC_TRACE || !PcTrace.pcActive()) { return; }
    const rec = PcTrace.base('preview');
    rec.r = PcTrace.text(text);
    PcTrace.emit(rec);
  }

  // ---- 出来事 (PCモードの入り切り・入力欄の出入り・IME のオンオフ・パネル) ----

  static ev(name: string, detail: string): void {
    if (!PC_TRACE) { return; }
    const rec = PcTrace.base('ev');
    rec.w = name;
    rec.d = detail;
    PcTrace.emit(rec);
  }

  // ---- 中身 ----

  private static base(kind: string): TraceRecord {
    PcTrace.seq++;
    const rec: TraceRecord = { q: PcTrace.seq, t: Date.now(), s: PcTrace.session, k: kind, kid: PcTrace.lastKid };
    if (PcTrace.hidden()) { rec.sec = true; }
    return rec;
  }

  private static emit(rec: TraceRecord): void {
    try {
      console.info(`shuntiIME ${MARK} ${JSON.stringify(rec)}`);
    } catch (_e) {
      // 記録に失敗しても入力は止めない
    }
  }

  private static pcActive(): boolean {
    return AppStorage.get<boolean>('pcModeActive') ?? false;
  }

  private static hidden(): boolean {
    return PcTrace.field !== FIELD_PLAIN;
  }

  // 伏せる欄では長さだけ (#5 = 5 文字)
  private static text(s: string): string {
    if (PcTrace.hidden()) { return `#${s.length}`; }
    return s.length > MAX_TEXT ? s.slice(0, MAX_TEXT) + '…' : s;
  }

  private static texts(a: string[]): string[] {
    return a.map((s: string) => PcTrace.text(s));
  }

  private static mods(e: InputKeyEvent): string {
    let m = '';
    if (e.ctrlKey === true) { m += 'C'; }
    if (e.altKey === true) { m += 'A'; }
    if (e.shiftKey === true) { m += 'S'; }
    if (e.logoKey === true) { m += 'M'; }
    if (e.capsLock === true) { m += 'L'; }
    if (e.numLock === true) { m += 'N'; }
    return m;
  }

  private static state(): TraceState {
    const cands = AppStorage.get<string[]>('candidates') ?? [];
    return {
      st: AppStorage.get<string>('inputState') ?? '',
      md: AppStorage.get<string>('inputMode') ?? '',
      rd: PcTrace.text(AppStorage.get<string>('composingText') ?? ''),
      pd: AppStorage.get<string>('pendingRomaji') ?? '',
      cr: AppStorage.get<number>('composingCaret') ?? -1,
      ce: AppStorage.get<number>('convEnd') ?? 0,
      cs: PcTrace.hidden() ? [] : PcTrace.texts(cands.slice(0, MAX_CANDS)),
      cn: cands.length,
      si: AppStorage.get<number>('selectedCandidateIndex') ?? 0,
      bs: PcTrace.texts(AppStorage.get<string[]>('bunsetsuRaw') ?? []),
      bt: PcTrace.texts(AppStorage.get<string[]>('bunsetsuTexts') ?? []),
      bc: AppStorage.get<number>('bunsetsuCurrent') ?? 0,
      sp: AppStorage.get<string>('pcSoftContent') ?? '',
    } as TraceState;
  }
}
