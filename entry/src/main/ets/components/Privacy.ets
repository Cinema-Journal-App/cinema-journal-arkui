import { common } from '@kit.AbilityKit'
import { util } from '@kit.ArkTS'
import { Journal } from '../model/Journal'
import { ReviewSwitch } from './StatsCharts'
import { FormSheet, PanelHeading, PanelHint } from './PanelParts'
import { ToolHeader } from './DiscoveryParts'
import { accent, ink, line, muted, onAccent, paper, surface } from './Design'

interface PrivacySection {
  heading: string
  paragraphs: string[]
}

interface PrivacyLocale {
  title: string
  date: string
  summary: string
  scope: string
  contactLabel: string
  siteLabel: string
  sections: PrivacySection[]
}

interface PrivacyDoc {
  contact: string
  site: string
  zh: PrivacyLocale
  en: PrivacyLocale
}

@ComponentV2
export struct PrivacyPanel {
  @Require @Param journal: Journal
  @Local lang: number = 0
  @Local doc: PrivacyDoc | undefined = undefined

  aboutToAppear(): void {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      const bytes = host.resourceManager.getRawFileContentSync('privacy.json')
      const text = util.TextDecoder.create('utf-8').decodeToString(new Uint8Array(bytes))
      this.doc = JSON.parse(text) as PrivacyDoc
    } catch (e) {
      console.error('读取隐私政策失败: ' + String(e))
    }
  }

  @Computed
  get content(): PrivacyLocale | undefined {
    if (!this.doc) { return undefined }
    return this.lang === 1 ? this.doc.en : this.doc.zh
  }

  private openUrl(url: string): void {
    try {
      const host = this.getUIContext().getHostContext() as common.UIAbilityContext
      host.openLink(url).catch((): void => {})
    } catch {
      this.journal.problem = '无法打开外部链接'
    }
  }

  build() {
    FormSheet({ journal: this.journal }) {
      Column() {
        ToolHeader({ journal: this.journal, caption: this.content ? this.content.title : '隐私政策' })
        Scroll() {
          Column() {
            Row() {
              ReviewSwitch({ labels: ['中文', 'English'], choice: this.lang, tag: 'privacyLanguage', reduced: this.journal.motionReduced,
                select: (i: number): void => { this.lang = i } })
            }.width('100%').justifyContent(FlexAlign.Center).padding({ top: 12, bottom: 14 })
            if (this.content) {
              Text(this.content.date).fontSize(12).fontColor(muted).width('100%')
                .padding({ left: 18, right: 18, bottom: 8 }).id('privacyDate')
              Text(this.content.summary).fontSize(15).lineHeight(24).fontColor(ink).fontWeight(FontWeight.Medium)
                .width('100%').padding(16).backgroundColor(surface).borderRadius(20)
                .border({ width: 0.8, color: line }).margin({ left: 16, right: 16 }).id('privacySummary')
              Text(this.content.scope).fontSize(13).lineHeight(21).fontColor(muted)
                .width('100%').padding({ left: 18, right: 18, top: 12, bottom: 4 })
              ForEach(this.content.sections, (section: PrivacySection, index: number): void => {
                PanelHeading({ caption: section.heading })
                Column() {
                  ForEach(section.paragraphs, (paragraph: string, pIndex: number): void => {
                    Text(paragraph).fontSize(14).lineHeight(23).fontColor(ink).width('100%')
                      .padding({ left: 16, right: 16, top: pIndex === 0 ? 14 : 4,
                        bottom: pIndex === section.paragraphs.length - 1 ? 14 : 6 })
                      .id('privacyP-' + index + '-' + pIndex)
                  })
                }.width('100%').backgroundColor(surface).borderRadius(20)
                  .border({ width: 0.7, color: line }).margin({ left: 16, right: 16 })
              }, (section: PrivacySection, index: number): string => String(index) + '-' + section.heading)
              Column({ space: 10 }) {
                Button(this.content.contactLabel).fontSize(14).fontColor(onAccent).backgroundColor(accent)
                  .width('100%').height(46).borderRadius(16).id('privacyContact')
                  .onClick((): void => { this.openUrl(this.doc?.contact ?? '') })
                Button(this.content.siteLabel).fontSize(14).fontColor(accent).backgroundColor(surface)
                  .border({ width: 1, color: line }).width('100%').height(46).borderRadius(16).id('privacySite')
                  .onClick((): void => { this.openUrl(this.doc?.site ?? '') })
              }.width('100%').padding({ left: 16, right: 16, top: 24 })
            } else {
              Text('隐私政策内容读取中…').fontColor(muted).padding(24).id('privacyFallback')
            }
          }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ maxWidth: 720 })
          .padding({ bottom: this.journal.panelBottom + 48 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).id('privacyScroll')
      }.backgroundColor(paper).width('100%').height('100%')
    }
  }
}

@ComponentV2
export struct CreditsPanel {
  @Require @Param journal: Journal

  build() {
    FormSheet({ journal: this.journal }) {
      Column() {
        ToolHeader({ journal: this.journal, caption: '素材与第三方说明' })
        Scroll() {
          Column() {
            PanelHeading({ caption: '影片资料与海报' })
            Column({ space: 12 }) {
              Column() {
                Image($rawfile('logos/tmdb.svg')).width(132).aspectRatio(273.42 / 35.52).objectFit(ImageFit.Contain)
                  .id('tmdbLogo')
              }.width('100%').height(64).justifyContent(FlexAlign.Center).backgroundColor('#FFFFFF')
                .borderRadius(12).alignItems(HorizontalAlign.Center)
              Text('This product uses the TMDB API but is not endorsed or certified by TMDB.')
                .fontSize(13).lineHeight(20).fontColor(ink).width('100%').id('tmdbAttribution')
              Text('影片资料与海报来自 The Movie Database（TMDB），TMDB 不背书或认证本产品。本应用未获 TMDB 官方授权标识，logo 仅用于标明数据来源。')
                .fontSize(13).lineHeight(21).fontColor(muted).width('100%')
            }.alignItems(HorizontalAlign.Start).width('100%').padding(16).backgroundColor(surface)
              .borderRadius(20).border({ width: 0.7, color: line }).margin({ left: 16, right: 16 }).id('creditsPanel')

            PanelHeading({ caption: '评分、影院与制式标识' })
            Column({ space: 10 }) {
              Text('IMDb 评分及附属评分数据通过 OMDb API 查询（需自行配置 Key），相关商标归各自权利人所有。')
                .fontSize(13).lineHeight(21).fontColor(ink).width('100%')
              Text('影院品牌与特效厅标识（如 IMAX、杜比、CINITY、CGS 等）仅用于如实标注你的观影场次所属影院或影厅制式，相关商标与图形归各自权利人所有，本应用与上述品牌无商业赞助或隶属关系。')
                .fontSize(13).lineHeight(21).fontColor(ink).width('100%')
            }.alignItems(HorizontalAlign.Start).width('100%').padding(16).backgroundColor(surface)
              .borderRadius(20).border({ width: 0.7, color: line }).margin({ left: 16, right: 16 })

            PanelHeading({ caption: '图标、字体与地图' })
            Column({ space: 10 }) {
              Text('界面返回、搜索、加减等基础图标来自 HarmonyOS 系统图标与系统符号资源，其余功能图标为应用内置 SVG 矢量素材。片名与正文使用 HarmonyOS 系统默认字体。')
                .fontSize(13).lineHeight(21).fontColor(ink).width('100%')
              Text('离线轮廓图使用 Natural Earth 数据，仅作方位示意。华为地图服务（Map Kit）提供街道图和地点搜索。选择 OpenStreetMap 后，地点搜索由 Photon 提供。')
                .fontSize(13).lineHeight(21).fontColor(ink).width('100%')
              Text('© OpenStreetMap contributors · ODbL').fontSize(13).fontColor(accent)
                .onClick((): void => {
                  const host = this.getUIContext().getHostContext() as common.UIAbilityContext
                  host.openLink('https://www.openstreetmap.org/copyright').catch((): void => {})
                })
            }.alignItems(HorizontalAlign.Start).width('100%').padding(16).backgroundColor(surface)
              .borderRadius(20).border({ width: 0.7, color: line }).margin({ left: 16, right: 16 })

            PanelHint({ caption: '影片海报与文字介绍版权归原作者及发行方所有，仅在你的个人观影记录中展示。' })
          }.alignItems(HorizontalAlign.Start).width('100%').constraintSize({ maxWidth: 720 })
          .padding({ bottom: this.journal.panelBottom + 48 })
        }.width('100%').layoutWeight(1).align(Alignment.Top).scrollBar(BarState.Off).id('creditsScroll')
      }.backgroundColor(paper).width('100%').height('100%')
    }
  }
}
