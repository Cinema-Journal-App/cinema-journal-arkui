import { common } from '@kit.AbilityKit'
import { LengthMetrics, uiMaterial, UIContext, window } from '@kit.ArkUI'
import { deviceInfo } from '@kit.BasicServicesKit'
import { Journal } from '../model/Journal'
import { Film } from '../model/Library'

export const paper: Resource = $r('app.color.paper')
export const surface: Resource = $r('app.color.surface')
export const ink: Resource = $r('app.color.ink')
export const muted: Resource = $r('app.color.muted')
export const accent: Resource = $r('app.color.accent')
export const amber: Resource = $r('app.color.amber')
export const onAccent: Resource = $r('app.color.on_accent')
export const line: Resource = $r('app.color.line')
export const mono: string = 'Noto Sans Mono, monospace'
export const serif: string = 'Noto Serif, serif'

export const floatingTitle: NavigationTitleOptions = {
  barStyle: BarStyle.STACK, backgroundColor: Color.Transparent,
  paddingStart: LengthMetrics.vp(0), paddingEnd: LengthMetrics.vp(0)
}

// 系统材质需要挂在 Navigation 或 NavDestination 的标题栏里。
export class TitleMaterial implements AttributeModifier<CommonAttribute> {
  private readonly reduced: boolean
  private readonly tint: ResourceColor

  constructor(reduced: boolean, tint: ResourceColor = Color.Transparent) {
    this.reduced = reduced
    this.tint = tint
  }

  applyNormalAttribute(target: CommonAttribute): void {
    if (deviceInfo.apiAvailable('26.0.0')) {
      if (uiMaterial.isImmersiveMaterialSupported()) {
        const style: uiMaterial.ImmersiveOptions = {
          style: uiMaterial.ImmersiveStyle.THIN, materialColor: this.tint, interactive: !this.reduced
        }
        if (!this.reduced) { style.lightEffect = {} }
        target.systemMaterial(new uiMaterial.ImmersiveMaterial(style))
      }
    }
  }
}

// 标题栏保留原生光感；普通浮层统一用 50% 底色着色的局部磨砂，文字与图标保持实色。
export function isDark(ui: UIContext): boolean {
  const rgb = themeColor(ui, paper) & 0xFFFFFF
  const r = (rgb >> 16) & 255
  const g = (rgb >> 8) & 255
  const b = rgb & 255
  return (r * 299 + g * 587 + b * 114) / 1000 < 128
}

export function floatFill(ui: UIContext): number {
  return 0x80000000 + (themeColor(ui, surface) & 0xFFFFFF)
}

export function keyboardOpen(ui: UIContext): boolean {
  try {
    const ctx = ui.getHostContext() as common.UIAbilityContext
    const win = ctx.windowStage.getMainWindowSync()
    return win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD).bottomRect.height > 0
  } catch {
    return false
  }
}

@ComponentV2
export struct RoundAction {
  @Require @Param symbolImage: Resource
  @Require @Param labelText: string
  @Param circleColor: ResourceColor = surface
  @Param tint: Resource | number = ink
  @Param diameter: number = 44
  @Param glyphSize: number = 22
  @Param frosted: boolean = true
  @Event act: () => void = () => {}

  build() {
    Button({ type: ButtonType.Circle }) {
      Image(this.symbolImage).width(this.glyphSize).height(this.glyphSize).objectFit(ImageFit.Contain)
        .colorFilter(iconColor(this.getUIContext(), this.tint))
    }.width(this.diameter).height(this.diameter)
    .backgroundColor(this.frosted && this.circleColor === surface ? floatFill(this.getUIContext()) : this.circleColor)
    .backgroundBlurStyle(this.frosted ? BlurStyle.Thin : BlurStyle.NONE)
    .border({ width: 0.8, color: line })
    .shadow({ radius: 7, offsetY: 2, color: '#13000000' })
    .accessibilityText(this.labelText).onClick((): void => { this.act() })
  }
}

@ComponentV2
export struct BarAction {
  @Require @Param actionId: string
  @Require @Param caption: string
  @Param available: boolean = true
  @Event act: () => void = () => {}

  build() {
    Button(this.caption).id(this.actionId).fontSize(16).fontWeight(600).fontColor(this.available ? accent : muted)
      .backgroundColor(surface).border({ width: 0.8, color: line }).height(44).padding({ left: 16, right: 16 })
      .constraintSize({ minWidth: 64 }).shadow({ radius: 7, offsetY: 2, color: '#13000000' })
      .enabled(this.available).onClick((): void => this.act())
  }
}

@ComponentV2
export struct Chevron {
  @Param tint: ResourceColor = muted
  @Param side: number = 13

  build() {
    Image($r('sys.media.ohos_ic_public_arrow_left')).width(this.side).height(this.side)
      .objectFit(ImageFit.Contain).fillColor(this.tint).rotate({ angle: 180 }).accessibilityLevel('no')
  }
}

@ComponentV2
export struct EmptyState {
  @Param glyph: Resource = $r('app.media.action_verified')
  @Require @Param headline: string
  @Require @Param detail: string

  build() {
    Column({ space: 6 }) {
      Image(this.glyph).width(58).height(58).margin({ bottom: 12 })
        .objectFit(ImageFit.Contain).colorFilter(iconColor(this.getUIContext(), muted)).opacity(0.8)
      Text(this.headline).fontSize(20).fontColor(ink).fontWeight(FontWeight.Bold)
      Text(this.detail).fontSize(14).lineHeight(20).fontColor(muted).textAlign(TextAlign.Center)
        .constraintSize({ maxWidth: 270 })
    }.width('100%').padding({ top: 40 })
  }
}

@ComponentV2
export struct SmallLabel {
  @Require @Param caption: string
  @Param tint: ResourceColor = muted

  build() {
    Text(this.caption).fontSize($r('app.float.eyebrow')).fontWeight(FontWeight.Medium).fontColor(this.tint)
      .letterSpacing($r('app.float.tracking')).maxLines(1)
  }
}

export function confirmDelete(ui: UIContext, journal: Journal, film: Film): void {
  const m = film.record
  journal.setOverlay('alert', true)
  ui.showAlertDialog({
    title: '删除这条记录？',
    message: '将从片库删除《' + m.title + '》在 ' + m.date + ' 的观影记录。',
    primaryButton: { value: '取消', action: (): void => {} },
    secondaryButton: { value: '删除', fontColor: '#C33E30', action: (): void => { journal.remove(m.id) } },
    onWillAppear: (): void => { journal.setOverlay('alert', true) },
    onDidDisappear: (): void => { journal.setOverlay('alert', false) }
  })
}

export function paperTint(ui: UIContext, alpha: string): string {
  const rgb = themeColor(ui, paper) & 0xFFFFFF
  return '#' + alpha + rgb.toString(16).padStart(6, '0')
}

export function themeColor(ui: UIContext, tint: Resource): number {
  try {
    return ui.getHostContext()!.resourceManager.getColorSync(tint.id)
  } catch {
    return 0xFF78716C
  }
}

export function iconColor(ui: UIContext, tint: Resource | number): ColorFilter {
  const rgb = typeof tint === 'number' ? tint : themeColor(ui, tint)
  return new ColorFilter([
    0, 0, 0, ((rgb >> 16) & 255) / 255, 0,
    0, 0, 0, ((rgb >> 8) & 255) / 255, 0,
    0, 0, 0, (rgb & 255) / 255, 0,
    0, 0, 0, 1, 0
  ])
}
