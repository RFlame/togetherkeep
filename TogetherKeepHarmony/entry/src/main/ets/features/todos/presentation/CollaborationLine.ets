import { Todo, User } from '../domain/TodoRepository'
import { TodoListModel } from './TodoListModel'

const AVATAR_COLORS: string[] = ['#426950', '#6b526b', '#3b6476', '#81583d', '#765242', '#476682']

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
  @Param whiteBorder: boolean = false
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
    .border({ width: this.whiteBorder ? 1 : 0, color: Color.White })
    .accessibilityLevel('no')
  }
}

@ComponentV2
export struct CollaborationLine {
  @Require @Param todo: Todo
  @Require @Param model: TodoListModel
  @Param diameter: number = 17
  @Local lineWidth: number = 0

  private avatars(): number {
    const count = Math.min(3, this.model.collaborators(this.todo).length)
    const available = this.lineWidth - 75
    // Reserve space for the creator and the count before expanding the avatar group.
    for (let visible = count; visible > 0; visible--) {
      if (this.groupWidth(visible) <= available) return visible
    }
    return 0
  }

  private facesWidth(visible: number): number {
    return this.diameter + (visible - 1) * (this.diameter - 6)
  }

  private groupWidth(visible: number): number {
    const hidden = this.todo.members.length - 1 - visible
    return this.facesWidth(visible) + (hidden > 0 ? (hidden > 9 ? 20 : 15) : 0)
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
        if (this.avatars() > 0) {
          Stack() {
            ForEach(this.model.collaborators(this.todo).slice(0, this.avatars()), (user: User, index: number) => {
              MemberAvatar({ user: user, model: this.model, diameter: this.diameter, whiteBorder: true })
                .position({ x: index * (this.diameter - 6), y: 0 })
            }, (user: User) => user.id)
            if (this.todo.members.length - 1 > this.avatars()) {
              Text('+' + (this.todo.members.length - 1 - this.avatars()))
                .fontSize(9).fontColor($r('app.color.collaboration_accent'))
                .height(this.diameter).position({ x: this.facesWidth(this.avatars()), y: 0 })
            }
          }.width(this.groupWidth(this.avatars())).height(this.diameter).flexShrink(0)
          .accessibilityLevel('no-hide-descendants')
        }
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
