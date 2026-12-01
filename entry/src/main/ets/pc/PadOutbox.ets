// 入力パッド (pages/PadPage) で打って送った文章の受け渡し。
//
// HarmonyOS PC の Android コンテナの欄は物理キーが IME に届かない (OS がコンテナから IME への呼び出しを断る) が、
// IME から欄への書き込み (insertText) は届く。そこで、普通の入力欄があるパッドの窓で打って (物理キーで変換も
// いつもどおり)、送ると窓を閉じ、フォーカスが戻った欄に IME が入れる。
//
// パッド (UIAbility) と IME (入力メソッドの拡張) は別のプロセスで、filesDir もパスは同じでも中身は別
// (パッドが置いたファイルが IME から見えなかった)。両方から読み書きできるクリップボードで渡す:
// 普通のテキスト (うまく入らなかったら手で Ctrl+V で貼れる) と、このアプリだけが見分ける種類 PAD_MIME
// (送った時刻と文章) を 1 つのデータにして置く。IME は欄に入るたびに見て、新しいものを 1 回だけ入れる。
// 送った文章はクリップボードにも残る。
import pasteboard from '@ohos.pasteboard';
import util from '@ohos.util';
import { PcTrace } from './PcTrace';  // [PC-TRACE]

const PAD_MIME: string = 'application/x-shunti-pad';
// 送ってから欄に戻るまでの上限。これより古い文章は入れない (送ったまま別のことをして、後で関係ない欄に入らないように)
const MAX_AGE_MS: number = 120000;

interface PadOutboxEntry {
  t: number;
  text: string;
}

export class PadOutbox {
  // IME が入れた最後の文章の時刻 (同じものを欄に入るたびに入れ直さない)
  private static deliveredAt: number = 0;

  // パッドから: 文章をクリップボードに置く
  static put(text: string): Promise<void> {
    const bytes = new util.TextEncoder().encodeInto(JSON.stringify({ t: Date.now(), text: text } as PadOutboxEntry));
    const buf = bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength) as ArrayBuffer;
    const rec: Record<string, pasteboard.ValueType> = {};
    rec[pasteboard.MIMETYPE_TEXT_PLAIN] = text;   // 1 つ目が既定の種類 (ほかのアプリの貼り付けはこれ)
    rec[PAD_MIME] = buf;
    return pasteboard.getSystemPasteboard().setData(pasteboard.createData(rec)).then(() => {
      PcTrace.ev('pad', `put ok ${text.length} chars`);  // [PC-TRACE]
    });
  }

  // IME から: パッドから送られたまだ入れていない文章 (MAX_AGE_MS 以内)。無ければ ''
  static take(): Promise<string> {
    return pasteboard.getSystemPasteboard().getData().then((data: pasteboard.PasteData) => {
      const n = data.getRecordCount();
      const types = n > 0 ? data.getRecord(0).mimeType : '';
      PcTrace.ev('pad', `take records=${n} type0=${types} has=${data.hasType(PAD_MIME)}`);  // [PC-TRACE]
      if (n === 0) { return ''; }
      const record = data.getRecord(0);
      // 既定でない種類は getData で読む。読めなければ record.data (種類 -> 中身) も見る
      return record.getData(PAD_MIME).then((v: pasteboard.ValueType) => v, (e: Error) => {
        PcTrace.ev('pad', `take getData error ${JSON.stringify(e)}`);  // [PC-TRACE]
        return record.data[PAD_MIME] as pasteboard.ValueType;
      }).then((v: pasteboard.ValueType) => PadOutbox.decode(v));
    }).catch((e: Error) => {
      PcTrace.ev('pad', `take error ${JSON.stringify(e)}`);  // [PC-TRACE]
      return '';
    });
  }

  private static decode(v: pasteboard.ValueType): string {
    if (!(v instanceof ArrayBuffer)) {
      PcTrace.ev('pad', `take no pad data (${typeof v})`);  // [PC-TRACE]
      return '';
    }
    const e = JSON.parse(util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(v))) as PadOutboxEntry;
    if (typeof e.text !== 'string' || e.t <= PadOutbox.deliveredAt || Date.now() - e.t > MAX_AGE_MS) {
      PcTrace.ev('pad', `take skip age=${Date.now() - e.t}ms delivered=${e.t <= PadOutbox.deliveredAt}`);  // [PC-TRACE]
      return '';
    }
    PadOutbox.deliveredAt = e.t;
    return e.text;
  }
}
