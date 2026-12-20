import { SegmentButton, SegmentButtonIconTextItem, SegmentButtonItemTuple, SegmentButtonOptions } from '@kit.ArkUI'
import { PreferenceManager } from '../../../config/UserConfig'
import { ImageLoadMode } from '../../../config/v1/default'
import { PreferenceState } from '../../../pages/NavProvider/NavigationPage'
import { FontSizeEnum } from '../../fontSize/FontSizeEnum'

export const ImageLoadDesc: string[] = [
  '不会主动加载图片，仍可以通过点击图片位置进行加载',
  '使用数据流量时，不会主动加载图片，仍可以通过点击图片位置进行加载',
  '总是加载帖子内图片'
]

@Component
export struct ImageLoadPref {
  @Consume @Watch('stateChanged') appState: PreferenceState
  @State segmentOption: SegmentButtonOptions = SegmentButtonOptions.capsule({
    buttons: ['不主动加载', '有WIFI时', '总是'].map(v => ({ text: v } as SegmentButtonIconTextItem)) as SegmentButtonItemTuple,
    multiply: false,
    fontSize: FontSizeEnum[this.appState.fontSize].vp16,
    selectedFontSize: FontSizeEnum[this.appState.fontSize].vp16,
    backgroundBlurStyle: BlurStyle.BACKGROUND_THICK
  })
  @State @Watch('selectedChanged') selected: ImageLoadMode[] = [this.appState.imageLoadMode]

  stateChanged(): void {
    this.segmentOption.fontSize = this.segmentOption.selectedFontSize = FontSizeEnum[this.appState.fontSize].vp16
  }

  selectedChanged(): void {
    const mode = this.selected[0]
    if (mode !== undefined && mode != this.appState.imageLoadMode) {
      PreferenceManager.modify(conf => {
        conf.image_load_mode = mode
        this.appState.imageLoadMode = mode
      })
    }
  }

  build() {
    SegmentButton({
      options: this.segmentOption,
      selectedIndexes: $selected
    })
  }
}
