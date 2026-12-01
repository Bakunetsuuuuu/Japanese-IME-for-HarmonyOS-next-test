// 入力パッドの窓 (pages/PadPage)。Android コンテナの欄に日本語を入れるために、言語バーの Zori-chan のボタンから開く
// (pc/PadOutbox のコメント)。画面の下の方に横長で出す
import { UIAbility } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';

const PAD_W_VP: number = 720;
const PAD_H_VP: number = 230;
const PAD_BOTTOM_VP: number = 140;   // 画面の下端 (Dock) から離す分

export default class PadAbility extends UIAbility {
  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/PadPage', (err: BusinessError) => {
      if (err.code) { console.error('shuntiIME pad loadContent error', JSON.stringify(err)); }
    });
    try {
      const win = windowStage.getMainWindowSync();
      const d = display.getDefaultDisplaySync();
      const dp = d.densityPixels > 0 ? d.densityPixels : 1;
      const w = Math.round(Math.min(PAD_W_VP * dp, d.width * 0.9));
      const h = Math.round(PAD_H_VP * dp);
      const x = Math.round((d.width - w) / 2);
      const y = Math.max(0, Math.round(d.height - h - PAD_BOTTOM_VP * dp));
      win.resize(w, h).then(() => win.moveWindowTo(x, y)).catch((e: BusinessError) => {
        console.error('shuntiIME pad place error', JSON.stringify(e));
      });
    } catch (e) {
      console.error('shuntiIME pad window error', JSON.stringify(e));
    }
  }
}
