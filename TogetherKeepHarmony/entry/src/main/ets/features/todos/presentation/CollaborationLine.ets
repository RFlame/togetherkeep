import { Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'

const AVATAR_COLORS: string[] = ['#426950', '#6b526b', '#3b6476', '#81583d', '#765242', '#476682']
// v1.3: collaborator faces overlap by ~30% with a 2vp paper-coloured ring; the
// creator avatar + name stay in front. (v1.1 side-by-side rule is retired.)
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

@ComponentV2
export struct CollaborationLine {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  // v1.3: keep up to three overlapping faces, the +N badge, the count and the creator name.
  @Param diameter: number = 14
  @Local lineWidth: number = 0

  private avatars(): number {
    const count = Math.min(3, this.model.collaborators(this.todo).length)
    const available = this.lineWidth - 75
    // Reserve space for the creator, the +N badge and the count; drop faces first on narrow cards.
    for (let visible = count; visible > 0; visible--) {
      if (this.groupWidth(visible) <= available) return visible
    }
    return 0
  }

  private overlap(): number {
    return Math.round(this.diameter * 0.3)
  }

  private facesWidth(visible: number): number {
    // v1.3: visible faces overlap by ~30% of the diameter.
    if (visible <= 0) return 0
    return visible * this.diameter - (visible - 1) * this.overlap()
  }

  private plusWidth(hidden: number): number {
    return hidden > 9 ? 18 : 12
  }

  private groupWidth(visible: number): number {
    const hidden = this.todo.members.length - 1 - visible
    if (hidden <= 0) return this.facesWidth(visible)
    return this.facesWidth(visible) + (visible > 0 ? AVATAR_GAP : 0) + this.plusWidth(hidden)
  }

  build() {
    Row({ space: 3 }) {
      Row({ space: 2 }) {
        MemberAvatar({ user: this.model.creator(this.todo), model: this.model, diameter: this.diameter })
        Text(this.model.memberName(this.model.creator(this.todo)))
          .fontSize(10).fontColor($r('app.color.collaboration_ink'))
          .layoutWeight(1).maxLines(1).textOverflow({ overflow: TextOverflow.Ellipsis })
      }.layoutWeight(1).constraintSize({ minWidth: 0 })
      .accessibilityGroup(true).accessibilityText('创建者 ' + this.model.memberName(this.model.creator(this.todo)))
      if (this.todo.members.length > 1) {
        // v1.3: overlapping faces with a 2vp ring; the +N badge follows the cluster.
        Row({ space: AVATAR_GAP }) {
          Row({ space: -this.overlap() }) {
            ForEach(this.model.collaborators(this.todo).slice(0, this.avatars()), (user: User) => {
              MemberAvatar({ user: user, model: this.model, diameter: this.diameter, ring: true })
            }, (user: User) => user.id)
          }.width(this.facesWidth(this.avatars())).height(this.diameter).flexShrink(0)
          if (this.todo.members.length - 1 > this.avatars()) {
            Text('+' + (this.todo.members.length - 1 - this.avatars()))
              .fontSize(9).fontColor($r('app.color.collaboration_accent')).height(this.diameter)
          }
        }.width(this.groupWidth(this.avatars())).height(this.diameter).flexShrink(0)
        .accessibilityLevel('no-hide-descendants')
        Text('共 ' + this.todo.members.length + ' 人').fontSize(10).fontColor($r('app.color.collaboration_ink'))
          .maxLines(1).flexShrink(0).accessibilityText(this.model.collaboratorLabel(this.todo))
      } else {
        Text('仅自己').fontSize(10).fontColor($r('app.color.collaboration_ink')).maxLines(1).flexShrink(0)
      }
    }.width('100%').onSizeChange((_before: SizeOptions, after: SizeOptions) => {
      if (typeof after.width === 'number') this.lineWidth = after.width
    })
  }
}
