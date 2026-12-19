import { LengthMetrics } from '@kit.ArkUI'
import { Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'

const AVATAR_COLORS: string[] = ['#426950', '#6b526b', '#3b6476', '#81583d', '#765242', '#476682']
// v1.6: collaborator faces overlap by ~30% and each one carries a 2vp ring in the colour of the
// surface it sits on (design `.avatars .avatar { box-shadow: 0 0 0 2px var(--raised) }` /
// `.row .avatars .avatar { … var(--paper) }`). The ring is a box-shadow, so it must not change
// the avatar's layout box: the wrapper is 2vp larger on every side and pulls the margin back.
const AVATAR_RING = 2
// 设计 .avatars .avatar-extra：与前一个头像框（不含环）留 3。
const AVATAR_GAP = 3

function avatarColor(id: string): string {
  let hash = 0
  for (let index = 0; index < id.length; index++) {
    hash = ((hash * 31) + id.charCodeAt(index)) | 0
  }
  return AVATAR_COLORS[(hash >>> 0) % AVATAR_COLORS.length]
}

@ComponentV2
export struct MemberAvatar {
  @Require @Param user: User
  @Require @Param model: TodoListModel
  @Param diameter: number = 18
  @Param ring: boolean = false
  // 环取所在底面的颜色：卡片是 raised（panel），列表行是 paper。
  @Param ringColor: Resource = $r('app.color.panel')
  @Local failedUrl: string = ''
  @Local localUri: string = ''
  private request: number = 0
  private timer: number = -1

  aboutToAppear(): void {
    this.refreshAvatar()
    this.timer = setInterval(() => this.refreshAvatar(), 300_000)
  }

  aboutToDisappear(): void {
    this.request++
    clearInterval(this.timer)
  }

  @Monitor('user')
  avatarChanged(): void {
    this.localUri = ''
    this.refreshAvatar()
  }

  private async refreshAvatar(): Promise<void> {
    const request = ++this.request
    try {
      const uri = await this.model.avatarFile(this.user)
      if (request === this.request) this.localUri = uri
    } catch (_) {
      if (request === this.request) this.localUri = ''
    }
  }

  @Builder
  face() {
    Stack() {
      Text(Array.from(this.user.name?.trim() || '未')[0])
        .fontSize(Math.round(this.diameter * 0.48)).lineHeight(Math.round(this.diameter * 0.48)).halfLeading(true)
        .fontWeight(FontWeight.Bold).fontColor(Color.White)
      if (this.localUri && this.failedUrl !== this.localUri) {
        Image(this.localUri).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => { this.failedUrl = this.localUri })
      }
    }.width(this.diameter).height(this.diameter).borderRadius(this.diameter / 2).clip(true)
    .backgroundColor(avatarColor(this.user.id))
    .accessibilityLevel('no')
  }

  build() {
    if (this.ring) {
      // 设计 .avatars .avatar 的 box-shadow 0 0 0 2px：脸本身仍是 18 的实心圆，环向外溢出 2，不占布局尺寸。
      Stack() {
        this.face()
      }.width(this.diameter + AVATAR_RING * 2).height(this.diameter + AVATAR_RING * 2)
        .borderRadius(this.diameter / 2 + AVATAR_RING)
        .backgroundColor(this.ringColor)
        .margin({ top: -AVATAR_RING, bottom: -AVATAR_RING, left: -AVATAR_RING, right: -AVATAR_RING })
    } else {
      this.face()
    }
  }
}

/// 创建者行：由 [头像] 名字 在 YYYY-MM-DD 创建；创建时间缺失时省略「在 …」。
/// `date` is already formatted by the screen so both surfaces read the same text.
@ComponentV2
export struct CreatorLine {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  @Param date: string = ''
  // 设计稿 creatorLine(todo, size)：卡片传 14、列表行传 17。
  @Param diameter: number = 14

  private spoken(): string {
    return this.date ? '由 ' + this.model.creatorName(this.todo) + ' 在 ' + this.date + ' 创建' :
      '由 ' + this.model.creatorName(this.todo) + ' 创建'
  }

  build() {
    // 设计 .creator-line：11px / 行高 1.6 = 17.6 的行盒，gap 4（换行后的行间距同样是 4）；
    // 两行时整行 17.6 × 2 + 4 = 39.2（设计节点 creator-line [27,253,172,292]）。
    Flex({ wrap: FlexWrap.Wrap, alignItems: ItemAlign.Center, space: { main: LengthMetrics.vp(4), cross: LengthMetrics.vp(4) } }) {
      Row({ space: 4 }) {
        Text('由').fontSize(11).lineHeight(17.6).halfLeading(true).fontColor($r('app.color.secondary_ink'))
        if (this.model.ownerMember(this.todo)) {
          MemberAvatar({ user: this.model.ownerMember(this.todo)!, model: this.model, diameter: this.diameter })
        }
        Text(this.model.creatorName(this.todo)).fontSize(11).fontWeight(FontWeight.Bold).lineHeight(17.6).halfLeading(true)
          .fontColor($r('app.color.secondary_ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
          .flexShrink(1)
      }.constraintSize({ maxWidth: '100%' })
      Text(this.date ? '在 ' + this.date + ' 创建' : '创建').fontSize(11).lineHeight(17.6).halfLeading(true).fontColor($r('app.color.secondary_ink'))
    }.width('100%')
    .accessibilityGroup(true).accessibilityText(this.spoken())
  }
}

/// 协作者头像组：最多 3 个 +「+N」，相邻叠压约 30%，每个带 2 单位底色描边环（环向外溢出，不占布局尺寸）。
/// 窄列按 3→2→1→0 收起；人数始终由朗读标签承担。
@ComponentV2
export struct CollaboratorStack {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  @Param diameter: number = 18
  // Width the stack may use; 0 (not measured yet) keeps every face.
  @Param available: number = 0
  // 环的颜色跟随所在底面：卡片 raised（panel）、列表行 paper。
  @Param ringColor: Resource = $r('app.color.panel')

  private people(): User[] { return this.model.collaborators(this.todo) }

  private overlap(): number { return Math.round(this.diameter * 0.3) }

  private facesWidth(visible: number): number {
    if (visible <= 0) return 0
    return visible * this.diameter - (visible - 1) * this.overlap()
  }

  private plusWidth(hidden: number): number { return hidden > 9 ? 18 : 12 }

  private groupWidth(visible: number): number {
    const hidden = this.people().length - visible
    if (hidden <= 0) return this.facesWidth(visible)
    return this.facesWidth(visible) + (visible > 0 ? AVATAR_GAP : 0) + this.plusWidth(hidden)
  }

  private faces(): number {
    const count = Math.min(3, this.people().length)
    if (this.available <= 0) return count
    // Drop faces first on narrow columns so the title keeps its room.
    for (let visible = count; visible > 0; visible--) {
      if (this.groupWidth(visible) <= this.available) return visible
    }
    return 0
  }

  build() {
    // The wrapper keeps a root node when there is nobody to show; a single-member
    // list has no collaborators, so its corner stays empty.
    Row() {
      if (this.people().length > 0) {
        Row({ space: AVATAR_GAP }) {
          Row({ space: -this.overlap() }) {
            ForEach(this.people().slice(0, this.faces()), (user: User) => {
              MemberAvatar({ user: user, model: this.model, diameter: this.diameter, ring: true, ringColor: this.ringColor })
            }, (user: User) => user.id)
          }.width(this.facesWidth(this.faces())).height(this.diameter).flexShrink(0)
          if (this.people().length > this.faces()) {
            // 设计 .avatar-extra：常规字重、line-height 1（字号 10 时行盒取 10）。
            Text('+' + (this.people().length - this.faces()))
              .fontSize(10).lineHeight(10).halfLeading(true).fontWeight(FontWeight.Normal).fontColor($r('app.color.secondary_ink'))
              .height(this.diameter).flexShrink(0)
          }
        }.height(this.diameter).flexShrink(0)
        .accessibilityGroup(true).accessibilityText(this.model.collaboratorLabel(this.todo))
      }
    }.flexShrink(0)
  }
}
