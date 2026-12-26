import { common } from '@kit.AbilityKit'
import { fileIo } from '@kit.CoreFileKit'
import { util } from '@kit.ArkTS'

let host: common.UIAbilityContext

export function installFixtures(context: common.UIAbilityContext): void {
  host = context
}

interface FixtureResponse {
  status: number
  headers: Record<string, string>
  body: string
}

function reply(status: number, body: string = ''): string {
  const result: FixtureResponse = { status: status, headers: {}, body: body }
  return JSON.stringify(result)
}

async function sample(name: string): Promise<string> {
  try {
    const bytes = await host.resourceManager.getRawFileContent('discovery/' + name + '.json')
    return reply(200, util.TextDecoder.create('utf-8').decodeToString(bytes))
  } catch {
    throw new Error('无法读取影片样本')
  }
}

async function mark(name: string): Promise<void> {
  try {
    const file = await fileIo.open(host.filesDir + '/' + name, fileIo.OpenMode.CREATE | fileIo.OpenMode.WRITE_ONLY)
    await fileIo.close(file)
  } catch {
    throw new Error('未能写入海报队列标记')
  }
}

export async function fixtureResponse(url: string): Promise<string> {
  try {
    if (url.startsWith('https://photon.komoot.io/api/?q=')) { return sample('places') }
    if (await fileIo.access(host.filesDir + '/film.offline')) { return reply(503) }
    if (url.includes('=invalid')) { return reply(401) }
    if (!url.includes('=fixture')) { return reply(503) }
    if (url.includes('/configuration?')) { return reply(200) }
    if (url.includes('omdbapi.com')) { return sample('ratings') }
    if (url.includes('/movie/7402?')) { return sample('details') }
    if (url.includes('/search/movie?')) {
      if (url.includes('&year=')) {
        await mark('auto.started')
        const until = Date.now() + 40000
        while (Date.now() < until && await fileIo.access(host.filesDir + '/auto.hold')) {
          await new Promise<void>((done: () => void): number => setTimeout(done, 80))
        }
        await mark('auto.finished')
      }
      const query = decodeURIComponent(url.split('query=')[1].split('&')[0])
      return ['银河漫游', 'Across', 'Across the Milky Way'].includes(query) ? sample('candidates') : reply(200, '{"results":[]}')
    }
    return reply(404)
  } catch {
    throw new Error('影片服务样本请求失败')
  }
}

export async function downloadCover(url: string): Promise<ArrayBuffer> {
  try {
    if (await fileIo.access(host.filesDir + '/film.offline')) { throw new Error('Offline') }
    const data = await host.resourceManager.getRawFileContent('discovery' + url.slice(url.lastIndexOf('/')))
    return data.buffer
  } catch {
    throw new Error('无法读取海报样本')
  }
}
