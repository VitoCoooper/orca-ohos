import connection from '@ohos.net.connection'

export const NetworkStateType = { ETHERNET: 'ETHERNET', WIFI: 'WIFI', CELLULAR: 'CELLULAR', UNKNOWN: 'UNKNOWN' }

export async function getNetworkStateAsync() {
  const handle = await connection.getDefaultNet()
  if (!handle.netId) return { type: NetworkStateType.UNKNOWN, isConnected: false }
  const { bearerTypes } = await connection.getNetCapabilities(handle)
  const type = bearerTypes.includes(connection.NetBearType.BEARER_WIFI) ? NetworkStateType.WIFI
    : bearerTypes.includes(connection.NetBearType.BEARER_ETHERNET) ? NetworkStateType.ETHERNET
    : bearerTypes.includes(connection.NetBearType.BEARER_CELLULAR) ? NetworkStateType.CELLULAR : NetworkStateType.UNKNOWN
  return { type, isConnected: true }
}

export async function getIpAddressAsync() {
  const handle = await connection.getDefaultNet()
  const { linkAddresses } = await connection.getConnectionProperties(handle)
  return linkAddresses.find(({ address }) => address.family === 1)?.address.address ?? '0.0.0.0'
}

export function addNetworkStateListener(listener) {
  const network = connection.createNetConnection()
  const update = () => void getNetworkStateAsync().then(listener).catch(() => {})
  network.on('netAvailable', update)
  network.on('netLost', update)
  network.on('netCapabilitiesChange', update)
  network.register(() => {})
  return { remove: () => network.unregister(() => {}) }
}
