// ===========================================================================
//  ★ 入力欄への呼び出しがどれだけ通るかを調べる (デバッグビルド専用・PC-TRACE の一部) ★
// ===========================================================================
//
// 同期の呼び出しに答えない欄 (HarmonyOS PC の Android コンテナの欄) で、IME から欄への非同期の呼び出しの
// どれが通るかを 1 つずつ試し、結果 (ok / error / timeout) と時間を PcTrace の ev 'probe' に出す。
// 物理キーは届かず、仮想キーボードの確定は入る。読み取り (返事が要るもの) と書き込みのどちらが通るのかの切り分け用。
//
// 書き込み (insertText で「あ」を入れて deleteForward で消す) は欄の中身を変えるので、IME の起動ごとに 1 回だけ
// (欄を離れて試せなかったときは数えない)。消すのが通らなければ「あ」が残る。1 つ試すごとに同じ欄にいるかを確かめ、
// 離れていたら止める (同じ client でも、移った先の欄に届いてしまう)
//
// 取り外し: このファイルと、呼び出しの行 (行末に // [PC-TRACE]) を消す (PcTrace.ets の冒頭の手順で一緒に消える)
// ===========================================================================

import inputMethodEngine from '@ohos.inputMethodEngine';
import { PcTrace, PC_TRACE } from './PcTrace';

const TIMEOUT_MS: number = 2000;

export class ClientProbe {
  private static wrote: boolean = false;
  private static running: boolean = false;

  // here: まだ同じ欄にいるか。欄を移ると同じ client でも移った先の欄に届くので、移ったら止める
  static run(client: inputMethodEngine.InputClient, here: () => boolean): void {
    if (!PC_TRACE || ClientProbe.running) { return; }
    ClientProbe.running = true;
    ClientProbe.runAll(client, here).catch(() => {}).finally(() => { ClientProbe.running = false; });
  }

  private static async runAll(client: inputMethodEngine.InputClient, here: () => boolean): Promise<void> {
    // 書き込みを先に (読み取りは返らないと 1 つ 2 秒待つので、後にすると待つ間に欄を離れやすい)
    if (!ClientProbe.wrote) {
      if (!ClientProbe.stillHere(here)) { return; }
      ClientProbe.wrote = true;
      await ClientProbe.step('insertText(あ)', () => client.insertText('あ').then((b: boolean) => `${b}`));
      await ClientProbe.sleep(500);
      if (!ClientProbe.stillHere(here)) { return; }
      await ClientProbe.step('deleteForward(1)', () => client.deleteForward(1).then((b: boolean) => `${b}`));
    }
    const reads: string[] = ['getEditorAttribute', 'getForward(5)', 'getBackward(5)', 'getTextIndexAtCursor'];
    for (const name of reads) {
      if (!ClientProbe.stillHere(here)) { return; }
      await ClientProbe.step(name, () => ClientProbe.read(client, name));
    }
  }

  private static read(client: inputMethodEngine.InputClient, name: string): Promise<string> {
    if (name === 'getEditorAttribute') {
      return client.getEditorAttribute().then((a: inputMethodEngine.EditorAttribute) =>
        `pattern=${a.inputPattern} preview=${a.isTextPreviewSupported} app=${a.bundleName ?? ''}`);
    }
    if (name === 'getForward(5)') { return client.getForward(5).then((t: string) => `len=${t.length}`); }
    if (name === 'getBackward(5)') { return client.getBackward(5).then((t: string) => `len=${t.length}`); }
    return client.getTextIndexAtCursor().then((i: number) => `${i}`);
  }

  private static stillHere(here: () => boolean): boolean {
    if (here()) { return true; }
    PcTrace.ev('probe', 'stopped: left the field');
    return false;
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
