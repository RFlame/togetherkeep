import { Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'

const AVATAR_COLORS: string[] = ['#426950', '#6b526b', '#3b6476', '#81583d', '#765242', '#476682']
// v1.3: collaborator faces overlap by ~30% with a 2vp paper-coloured ring so
// neighbouring faces stay visually separated.
const AVATAR_GAP = 2

function avatarColor(id: string): string {
  let hash = 0
  for (let index = 0; index < id.length; index++) {
    hash = ((hash * 31) + id.charCodeAt(index)) | 0
  }
  return AVATAR_COLORS[Math.abs(hash) % AVATAR_COLORS.length]
}

@ComponentV2
export struct MemberAvatar {
  @Require @Param user: User
  @Require @Param model: TodoListModel
  @Param diameter: number = 18
  @Param ring: boolean = false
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

  build() {
    Stack() {
      Text(Array.from(this.user.name?.trim() || '未')[0])
        .fontSize(this.diameter * 0.56).fontColor(Color.White)
      if (this.localUri && this.failedUrl !== this.localUri) {
        Image(this.localUri).width('100%').height('100%').objectFit(ImageFit.Cover)
          .onError(() => { this.failedUrl = this.localUri })
      }
    }.width(this.diameter).height(this.diameter).borderRadius(this.diameter / 2).clip(true)
    .backgroundColor(avatarColor(this.user.id))
    .borderWidth(this.ring ? 2 : 0).borderColor($r('app.color.panel'))
    .accessibilityLevel('no')
  }
}

/// 创建者行：由 [头像] 名字 在 YYYY-MM-DD 创建；创建时间缺失时省略「在 …」。
/// `date` is already formatted by the screen so both surfaces read the same text.
@ComponentV2
export struct CreatorLine {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  @Param date: string = ''

  private spoken(): string {
    return this.date ? '由 ' + this.model.creatorName(this.todo) + ' 在 ' + this.date + ' 创建' :
      '由 ' + this.model.creatorName(this.todo) + ' 创建'
  }

  build() {
    Row() {
      if (this.model.ownerMember(this.todo)) {
        Row() {
          MemberAvatar({ user: this.model.ownerMember(this.todo)!, model: this.model, diameter: 15 })
        }.margin({ right: 3 }).flexShrink(0)
      }
      Text('由 ').fontSize(11).fontColor($r('app.color.secondary_ink')).flexShrink(0)
      // The name is the only part allowed to shrink: a long name must never
      // push the creation date out of a narrow column.
      Text(this.model.creatorName(this.todo)).fontSize(11).fontWeight(600)
        .fontColor($r('app.color.secondary_ink')).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
        .flexShrink(1).constraintSize({ minWidth: 0 })
      if (this.date) {
        Text(' 在 ').fontSize(11).fontColor($r('app.color.secondary_ink')).flexShrink(0)
        Text(this.date).fontSize(11).fontColor($r('app.color.secondary_ink')).flexShrink(0)
      }
      Text(' 创建').fontSize(11).fontColor($r('app.color.secondary_ink')).flexShrink(0)
    }
    .width('100%')
    .accessibilityGroup(true).accessibilityText(this.spoken())
  }
}

/// 协作者头像组：最多 3 个 +「+N」，相邻叠压约 30%，每个带 2 单位纸色描边。
/// 窄列按 3→2→1→0 收起；人数始终由朗读标签承担。
@ComponentV2
export struct CollaboratorStack {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  @Param diameter: number = 18
  // Width the stack may use; 0 (not measured yet) keeps every face.
  @Param available: number = 0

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
              MemberAvatar({ user: user, model: this.model, diameter: this.diameter, ring: true })
            }, (user: User) => user.id)
          }.width(this.facesWidth(this.faces())).height(this.diameter).flexShrink(0)
          if (this.people().length > this.faces()) {
            Text('+' + (this.people().length - this.faces()))
              .fontSize(11).fontWeight(600).fontColor($r('app.color.secondary_ink'))
              .height(this.diameter).flexShrink(0)
          }
        }.height(this.diameter).flexShrink(0)
        .accessibilityGroup(true).accessibilityText(this.model.collaboratorLabel(this.todo))
      }
    }.flexShrink(0)
  }
}
