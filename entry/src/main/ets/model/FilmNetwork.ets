import { rcp } from '@kit.RemoteCommunicationKit'
import { core } from './Core'
import { RemoteTransport } from './RemoteTransport'

export interface FilmRequest {
  action: string
  key: string
  title?: string
  year?: number
  id?: number
  imdbId?: string
}

export async function requestFilm(request: FilmRequest): Promise<string> {
  const client = new RemoteTransport()
  try {
    return await core.serviceRequest(JSON.stringify(request), (s: string): Promise<string> => client.send(s))
  } finally {
    client.close()
  }
}

export async function downloadCover(url: string): Promise<ArrayBuffer> {
  try {
    const session = rcp.createSession()
    try {
      const response = await session.get(url)
      if (response.statusCode !== 200 || !response.body?.byteLength) { throw new Error('ImageUnavailable') }
      return response.body
    } finally {
      session.close()
    }
  } catch {
    throw new Error('未能下载海报')
  }
}
