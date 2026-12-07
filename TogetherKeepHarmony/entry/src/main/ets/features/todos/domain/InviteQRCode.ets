const INVITE_PREFIX = 'togetherkeep://invite/'

export function inviteQrPayload(code: string): string {
  return INVITE_PREFIX + code.toUpperCase()
}

export function parseInviteQr(payload: string): string {
  if (!payload.startsWith(INVITE_PREFIX)) return ''
  const code = payload.slice(INVITE_PREFIX.length)
  if (code.length !== 16 || /[^0-9a-fA-F]/.test(code)) return ''
  return code.toUpperCase()
}
