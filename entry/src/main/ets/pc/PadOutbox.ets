// 入力パッド (pages/PadPage) で打って送った文章の受け渡し。
//
// HarmonyOS PC の Android コンテナの欄は物理キーが IME に届かない (OS がコンテナから IME への呼び出しを断る) が、
// IME から欄への書き込み (insertText) は届く。そこで、普通の入力欄があるパッドの窓で打って (物理キーで変換も
// いつもどおり)、送ると窓を閉じ、フォーカスが戻った欄に IME が入れる。
// パッド (UIAbility) と IME (拡張) は別のプロセスなので、アプリ共通の filesDir のファイル 1 つで渡す。
import fs from '@ohos.file.fs';

const OUTBOX_FILE: string = 'pad_outbox.json';
// 送ってから欄に戻るまでの上限。これより古い文章は入れない (送ったまま別のことをして、後で関係ない欄に入らないように)
const MAX_AGE_MS: number = 120000;

interface PadOutboxEntry {
  t: number;
  text: string;
}

export class PadOutbox {
  static put(dir: string, text: string): void {
    try {
      const f = fs.openSync(`${dir}/${OUTBOX_FILE}`,
        fs.OpenMode.CREATE | fs.OpenMode.TRUNC | fs.OpenMode.WRITE_ONLY);
      fs.writeSync(f.fd, JSON.stringify({ t: Date.now(), text: text } as PadOutboxEntry));
      fs.closeSync(f);
    } catch (e) {
      console.error('shuntiIME pad outbox write error', JSON.stringify(e));
    }
  }

  // 送られた文章を取り出して消す。無い・古い・読めなければ ''
  static take(dir: string): string {
    const path = `${dir}/${OUTBOX_FILE}`;
    try {
      if (!fs.accessSync(path)) { return ''; }
      const raw = fs.readTextSync(path);
      fs.unlinkSync(path);
      const e = JSON.parse(raw) as PadOutboxEntry;
      if (typeof e.text !== 'string' || Date.now() - e.t > MAX_AGE_MS) { return ''; }
      return e.text;
    } catch (_e) {
      return '';
    }
  }
}
