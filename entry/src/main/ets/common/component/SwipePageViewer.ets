import { BasicDataSource, ReloadController } from '../BasicDataSource';
import { PullToRefresh, PullToRefreshStage } from './PullToRefresh';
import { LoadingIcon } from './LoadingIcon';

export class PageIndexDataSource extends BasicDataSource<number> {
  private pageCount: number

  constructor(pageCount: number) {
    super();
    this.pageCount = pageCount
  }

  public setPageCount(count: number) {
    this.pageCount = count
    this.notifyDataReload()
  }

  public totalCount(): number {
    return this.pageCount
  }

  public getData(index: number): number {
    return (index + 1)
  }
}

export enum PageLoadingSpot {
  none,
  center,
  bottom
}

export interface SwipePageLoadingIcon {
  show: (page: number, spot?: PageLoadingSpot) => void
  hide: (page: number) => void
}

@Component
export struct SwipePageViewer {
  @Prop @Require @Watch('maxPageUpdate') maxPage: number
  @Prop @Require @Watch('pullToRefreshEnableChanged') enablePullToRefresh: boolean
  dataSource: PageIndexDataSource = new PageIndexDataSource(this.maxPage)
  cacheCount: number = 1
  trackSettledPage: boolean = false
  @Link currentPage: number
  @Link @Watch('requestJump') jumpToPage: number
  @State currentSwiperIndex: number = 0
  @State swiperDisabled: boolean = false
  @State loadingSpot: Record<number, PageLoadingSpot> = {}
  @Provide dataControlCounter: number = 0
  @Provide @Watch('pullDownStageChanged') refreshStage: PullToRefreshStage = PullToRefreshStage.unactivated
  reloadCtrl: ReloadController = new ReloadController()
  useList: boolean = false

  maxPageUpdate() {
    this.dataSource.setPageCount(this.maxPage)
  }

  requestJump() {
    if (this.jumpToPage > 0 && this.jumpToPage <= this.maxPage) {
      this.currentSwiperIndex = this.jumpToPage - 1
      this.currentPage = this.jumpToPage
      this.jumpToPage = -1
    }
  }

  aboutToAppear(): void {
    this.requestJump()
    this.reloadCtrl.reload = (): void => this.allContentReload()
  }

  pullToRefreshEnableChanged() {
    if (!this.enablePullToRefresh && this.refreshStage == PullToRefreshStage.doLoading) {
      this.refreshStage = PullToRefreshStage.unactivated
    }
  }

  pullDownStageChanged() {
    if (this.refreshStage == PullToRefreshStage.pullDownBegin) {
      this.swiperDisabled = true
    } else {
      this.swiperDisabled = false
    }
    if (this.refreshStage == PullToRefreshStage.doLoading) {
      this.allContentReload()
    }
  }

  allContentReload() {
    if (this.maxPage > 0) {
      this.loadingSpot = {}
      this.dataControlCounter += 1
    } else {
      this.maxPage = 1
    }
  }

  @Builder
  blankBuilder() {
  }

  @BuilderParam contentBuilder: (page: number, index: number, loadingIcon: SwipePageLoadingIcon,
    scroller?: Scroller) => void = this.blankBuilder;

  build() {
    Swiper() {
      LazyForEach(this.dataSource, (page: number, index: number) => {
        Stack() {
          PullToRefresh({
            enable: this.enablePullToRefresh,
            stage: this.refreshStage,
            useList: this.useList,
            scroller: this.useList ? new ListScroller() : new Scroller(),
            contentBuilder: (scroller) => this.contentBuilder(page, index, {
              show: (page: number, spot?: PageLoadingSpot): void => {
                this.loadingSpot[page] = spot ?? PageLoadingSpot.center
              },
              hide: (page: number): void => {
                if (page == this.currentPage) {
                  this.refreshStage = PullToRefreshStage.unactivated
                  this.swiperDisabled = false
                }
                this.loadingSpot[page] = PageLoadingSpot.none
              }
            }, scroller)
          })
          if (this.loadingSpot[page] == PageLoadingSpot.center &&
            this.refreshStage != PullToRefreshStage.doLoading) {
            LoadingIcon({ iconSize: 64 })
          }
        }.width('100%')
        .height('100%')
      }, (page: number) => page.toString())
    }
    .cachedCount(this.cacheCount)
    .disableSwipe(this.swiperDisabled || this.maxPage <= 1)
    .indicator(false)
    .loop(false)
    .effectMode(EdgeEffect.None)
    .index($$this.currentSwiperIndex)
    .onAnimationStart((i, targetIndex) => {
      if (!this.trackSettledPage) {
        this.currentPage = targetIndex + 1
      }
    })
    .onChange(index => {
      if (this.trackSettledPage) {
        this.currentPage = index + 1
      }
    })
  }
}