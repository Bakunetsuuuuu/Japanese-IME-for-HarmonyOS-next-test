// ===========================================================================
//  ★ 入力欄への呼び出しがどれだけ通るかを調べる (デバッグビルド専用・PC-TRACE の一部) ★
// ===========================================================================
//
// 同期の呼び出しに答えない欄 (HarmonyOS PC の Android コンテナの欄) で、IME から欄への非同期の呼び出しの
// どれが通るかを 1 つずつ試し、結果 (ok / error / timeout) と時間を PcTrace の ev 'probe' に出す。
// 物理キーは届かず、仮想キーボードの確定は入る。読み取り (返事が要るもの) と書き込みのどちらが通るのかの切り分け用。
//
// 書き込み (insertText で「あ」を入れて deleteForward で消す) は欄の中身を変えるので、IME の起動ごとに 1 回だけ。
// 消すのが通らなければ「あ」が残る。
//
// 取り外し: このファイルと、呼び出しの行 (行末に // [PC-TRACE]) を消す (PcTrace.ets の冒頭の手順で一緒に消える)
// ===========================================================================

import inputMethodEngine from '@ohos.inputMethodEngine';
import { PcTrace, PC_TRACE } from './PcTrace';

const TIMEOUT_MS: number = 2000;

export class ClientProbe {
  private static wrote: boolean = false;
  private static running: boolean = false;

  static run(client: inputMethodEngine.InputClient): void {
    if (!PC_TRACE || ClientProbe.running) { return; }
    ClientProbe.running = true;
    ClientProbe.runAll(client).finally(() => { ClientProbe.running = false; });
  }

  private static async runAll(client: inputMethodEngine.InputClient): Promise<void> {
    await ClientProbe.step('getEditorAttribute', () => client.getEditorAttribute().then(
      (a: inputMethodEngine.EditorAttribute) => `pattern=${a.inputPattern} preview=${a.isTextPreviewSupported} app=${a.bundleName ?? ''}`));
    await ClientProbe.step('getTextIndexAtCursor', () => client.getTextIndexAtCursor().then((i: number) => `${i}`));
    await ClientProbe.step('getForward(5)', () => client.getForward(5).then((s: string) => `len=${s.length}`));
    await ClientProbe.step('getBackward(5)', () => client.getBackward(5).then((s: string) => `len=${s.length}`));
    if (ClientProbe.wrote) { return; }
    ClientProbe.wrote = true;
    await ClientProbe.step('insertText(あ)', () => client.insertText('あ').then((b: boolean) => `${b}`));
    await ClientProbe.sleep(300);
    await ClientProbe.step('getForward(1) after insert', () => client.getForward(1).then((s: string) => `"${s}"`));
    await ClientProbe.step('deleteForward(1)', () => client.deleteForward(1).then((b: boolean) => `${b}`));
  }

  // 1 つ試して ev 'probe' に「名前 結果 時間」を出す (TIMEOUT_MS 待っても返らなければ timeout)
  private static step(name: string, call: () => Promise<string>): Promise<void> {
    const t0 = Date.now();
    return new Promise<void>((resolve: () => void) => {
      let done = false;
      let timer: number = -1;
      const finish = (result: string): void => {
        if (done) { return; }
        done = true;
        clearTimeout(timer);
        PcTrace.ev('probe', `${name} ${result} ${Date.now() - t0}ms`);
        resolve();
      };
      timer = setTimeout(() => { finish('timeout'); }, TIMEOUT_MS);
      try {
        call().then((r: string) => { finish(`ok ${r}`); }).catch((e: Error) => {
          finish(`error ${JSON.stringify(e)}`);
        });
      } catch (e) {
        finish(`throw ${JSON.stringify(e)}`);
      }
    });
  }

  private static sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve: () => void) => { setTimeout(resolve, ms); });
  }
}
