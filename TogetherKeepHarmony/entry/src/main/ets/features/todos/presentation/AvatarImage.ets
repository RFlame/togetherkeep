import { util } from '@kit.ArkTS'
import { fileIo as fs } from '@kit.CoreFileKit'
import { image } from '@kit.ImageKit'

const MAX_AVATAR_BYTES = 256 * 1024

async function readOriginal(fd: number, size: number): Promise<ArrayBuffer> {
  fs.lseek(fd, 0, fs.WhenceType.SEEK_SET)
  const bytes = new Uint8Array(size)
  let offset = 0
  while (offset < size) {
    const chunk = new ArrayBuffer(size - offset)
    const read = await fs.read(fd, chunk)
    if (read <= 0) throw new Error('无法读取所选图片')
    bytes.set(new Uint8Array(chunk, 0, read), offset)
    offset += read
  }
  return bytes.buffer
}

function fittedSize(size: image.Size, longestEdge: number): image.Size {
  const scale = Math.min(1, longestEdge / Math.max(size.width, size.height))
  return {
    width: Math.max(1, Math.round(size.width * scale)),
    height: Math.max(1, Math.round(size.height * scale))
  }
}

async function encodeAvatar(source: image.ImageSource, info: image.ImageInfo): Promise<ArrayBuffer> {
  const packer = image.createImagePacker()
  try {
    // Encode the decoded pixels without the original metadata. PNG retains its alpha channel.
    for (const edge of [512, 384, 256, 192]) {
      const pixels = await source.createPixelMap({ desiredSize: fittedSize(info.size, edge) })
      try {
        const data = await packer.packToData(pixels, { format: info.mimeType, quality: 85 })
        if (data.byteLength > 0 && data.byteLength <= MAX_AVATAR_BYTES) return data
      } finally {
        await pixels.release()
      }
    }
  } finally {
    await packer.release()
  }
  throw new Error('图片无法处理至 256 KiB 以内，请选择其他图片')
}

export async function loadAvatarImage(uri: string): Promise<string> {
  const file = fs.openSync(uri, fs.OpenMode.READ_ONLY)
  try {
    const size = fs.statSync(file.fd).size
    if (size <= 0) throw new Error('无法读取所选图片')
    const source = image.createImageSource(file.fd)
    try {
      const info = await source.getImageInfo()
      if (info.mimeType !== 'image/png' && info.mimeType !== 'image/jpeg') {
        throw new Error('请选择 JPEG 或 PNG 图片')
      }
      let data: ArrayBuffer
      if (size <= MAX_AVATAR_BYTES) {
        // Decode once to reject unreadable images, then retain the original supported bytes.
        const pixels = await source.createPixelMap({ desiredSize: fittedSize(info.size, 512) })
        await pixels.release()
        data = await readOriginal(file.fd, size)
      } else {
        data = await encodeAvatar(source, info)
      }
      return 'data:' + info.mimeType + ';base64,' + new util.Base64Helper().encodeToStringSync(new Uint8Array(data))
    } finally {
      await source.release()
    }
  } finally {
    fs.closeSync(file)
  }
}
