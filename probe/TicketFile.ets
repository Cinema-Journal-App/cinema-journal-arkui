import { common } from '@kit.AbilityKit'
import { fileIo, fileUri } from '@kit.CoreFileKit'

export async function example(host: common.UIAbilityContext): Promise<string> {
  const bytes = await host.resourceManager.getRawFileContent('ticket.png')
  const path = host.cacheDir + '/ticket.png'
  const fd = await fileIo.open(path, fileIo.OpenMode.WRITE_ONLY | fileIo.OpenMode.CREATE | fileIo.OpenMode.TRUNC)
  try {
    await fileIo.write(fd.fd, bytes.buffer)
  } finally {
    await fileIo.close(fd)
  }
  return fileUri.getUriFromPath(path)
}
