import { common } from '@kit.AbilityKit'
import { window } from '@kit.ArkUI'

export async function styleBars(win: window.Window, dark: boolean): Promise<void> {
  const foreground = dark ? '#FFFFFFFF' : '#FF000000'
  try {
    await win.setWindowSystemBarProperties({
      statusBarColor: '#00000000', navigationBarColor: '#00000000',
      statusBarContentColor: foreground, navigationBarContentColor: foreground
    })
  } catch {
    console.warn('使用系统栏默认配色')
  }
}

// 窗口返回物理像素。相同一侧的挖孔与系统栏会重叠，只取较大的避让距离。
@ObservedV2
export class WindowInsets {
  @Trace top: number = 0
  @Trace bottom: number = 0
  @Trace left: number = 0
  @Trace right: number = 0
  @Trace largeWindow: boolean = false
  private win?: window.Window

  @Computed
  get sides(): Padding { return { left: this.left, right: this.right } }

  @Computed
  get topAndSides(): Padding { return { top: this.top, left: this.left, right: this.right } }

  @Computed
  get belowTitle(): Padding { return { top: this.top + 60, left: this.left, right: this.right } }

  // 键盘只改变页面可用高度。居中表单的显示方式跟随窗口本身。
  private resized = (size: window.Size): void => {
    const ui = this.win?.getUIContext()
    if (ui) { this.largeWindow = ui.px2vp(size.width) >= 720 && ui.px2vp(size.height) >= 540 }
  }

  private changed = (event: window.AvoidAreaOptions): void => {
    if (event.type === window.AvoidAreaType.TYPE_SYSTEM || event.type === window.AvoidAreaType.TYPE_CUTOUT ||
      event.type === window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR || event.type === window.AvoidAreaType.TYPE_KEYBOARD) {
      this.update()
    }
  }

  attach(ui: UIContext): void {
    try {
      this.win = (ui.getHostContext() as common.UIAbilityContext).windowStage.getMainWindowSync()
      this.win.on('windowSizeChange', this.resized)
      this.resized(this.win.getWindowProperties().windowRect)
      this.win.on('avoidAreaChange', this.changed)
      this.update()
    } catch {
      console.warn('窗口尚未就绪')
    }
  }

  detach(): void {
    this.win?.off('windowSizeChange', this.resized)
    this.win?.off('avoidAreaChange', this.changed)
    this.win = undefined
  }

  private update(): void {
    const win = this.win
    if (!win) { return }
    try {
      const ui = win.getUIContext()
      const bars = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM)
      const cutout = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_CUTOUT)
      const gesture = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR)
      const keyboard = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_KEYBOARD)
      this.top = ui.px2vp(Math.max(bars.topRect.height, cutout.topRect.height))
      // 键盘出现时，页面已缩到键盘上沿，手势条位于键盘下方。
      this.bottom = keyboard.bottomRect.height > 0 ? 0 :
        ui.px2vp(Math.max(bars.bottomRect.height, cutout.bottomRect.height, gesture.bottomRect.height))
      this.left = ui.px2vp(Math.max(bars.leftRect.width, cutout.leftRect.width, gesture.leftRect.width))
      this.right = ui.px2vp(Math.max(bars.rightRect.width, cutout.rightRect.width, gesture.rightRect.width))
    } catch {
      console.warn('暂时无法读取系统栏尺寸')
    }
  }
}
