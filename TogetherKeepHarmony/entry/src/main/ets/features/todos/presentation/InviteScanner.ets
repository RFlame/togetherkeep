import { abilityAccessCtrl, common } from '@kit.AbilityKit'
import { customScan, scanCore } from '@kit.ScanKit'
import { parseInviteQr } from '../domain/InviteQRCode'

@ComponentV2
export struct InviteScanner {
  @Event unavailable: (message: string) => void = () => {}
  @Event finish: (code: string) => void = () => {}
  @Local message: string = ''
  private controller: XComponentController = new XComponentController()
  private closed: boolean = false
  private initialized: boolean = false

  private async start(): Promise<void> {
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext
    if (!context || !canIUse('SystemCapability.Multimedia.Scan.ScanBarcode')) {
      this.unavailable('当前设备没有可用相机，请手动输入邀请码。')
      return
    }
    try {
      const grant = await abilityAccessCtrl.createAtManager().requestPermissionsFromUser(context, ['ohos.permission.CAMERA'])
      if (this.closed) return
      if (grant.authResults[0] !== 0) {
        // 设计稿「相机不可用」只有一种回退提示（没有可用相机 / 未授权），三端文案一致。
        this.unavailable('当前设备没有可用相机，请手动输入邀请码。')
        return
      }
      const size = this.controller.getXComponentSurfaceRect()
      customScan.init({ scanTypes: [scanCore.ScanType.QR_CODE] })
      this.initialized = true
      const results = await customScan.start({
        surfaceId: this.controller.getXComponentSurfaceId(), width: size.surfaceWidth, height: size.surfaceHeight
      })
      if (this.closed) return
      const code = results.length ? parseInviteQr(results[0].originalValue) : ''
      if (code) {
        this.finish(code)
      } else {
        this.message = '未识别为 TogetherKeep 邀请，请重扫或手动输入邀请码。'
      }
    } catch (_) {
      // 与上面两种回退同一句文案（三端一致），驱动按这句话在加入页找横幅。
      if (!this.closed) this.unavailable('当前设备没有可用相机，请手动输入邀请码。')
    }
  }

  aboutToDisappear(): void {
    this.closed = true
    if (this.initialized) this.release()
  }

  private async release(): Promise<void> {
    try { await customScan.stop() } catch (_) { /* Starting the preview may already have failed. */ }
    try { await customScan.release() } catch (_) { /* No active scanner. */ }
  }

  build() {
    Column({ space: 16 }) {
      Text('扫描邀请二维码').fontSize(15).lineHeight(24).halfLeading(true).fontWeight(FontWeight.Bold).fontColor(Color.White)
      Stack() {
        XComponent({ id: 'invite-camera', type: XComponentType.SURFACE, controller: this.controller })
          .width('100%').height('100%').onLoad(() => { this.start() })
        Image($r('app.media.scan_overlay')).width('100%').height('100%').accessibilityLevel('no')
      }.width(196).constraintSize({ maxWidth: '100%', maxHeight: '48%' }).aspectRatio(1).borderRadius(14).clip(true)
      Text(this.message || '将收到的邀请二维码对准相机').fontSize(12).lineHeight(19.4).halfLeading(true).fontColor('#CFC7B6')
      Button('手动输入邀请码', { type: ButtonType.Normal }).width('100%').height(44)
        .fontSize(14).fontWeight(FontWeight.Bold).borderRadius(10).backgroundColor('#2B2620').fontColor(Color.White)
        .onClick(() => { this.finish('') })
      Button('取消').height(44).fontSize(12.5).fontWeight(FontWeight.Bold).backgroundColor(Color.Transparent).fontColor('#E8C98A')
        .onClick(() => { this.finish('') })
    }.width('100%').height('100%').padding(22).justifyContent(FlexAlign.Center).backgroundColor('#151310')
  }
}
