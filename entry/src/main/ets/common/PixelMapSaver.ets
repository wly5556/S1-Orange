import { image } from '@kit.ImageKit'
import { fileIo as fs } from '@kit.CoreFileKit'
import { common } from '@kit.AbilityKit'

export async function savePixelMapToShareTempFile(context: common.UIAbilityContext,
  pixelMap: image.PixelMap): Promise<string> {
  const shareTempFilePath = `${context.tempDir}/S1_Orange_Share_${Date.now()}.png`
  try {
    const shareTempFile: fs.File = await fs.open(shareTempFilePath, fs.OpenMode.CREATE | fs.OpenMode.READ_WRITE)
    try {
      const packer: image.ImagePacker = image.createImagePacker()
      try {
        await packer.packToFile(pixelMap, shareTempFile.fd, {
          format: 'image/png',
          quality: 100
        })
      } finally {
        await packer.release()
      }
    } finally {
      await fs.close(shareTempFile)
    }
    return shareTempFilePath
  } catch (e) {
    return ''
  }
}
