/// 会话累计量，正文与套接字流量口径不同，不能相加。原生端负责计算总计。
typedef SocketBytes = ({int received, int sent});
typedef BtTraffic = ({
  SocketBytes trackerHttp,
  SocketBytes trackerUdp,
  SocketBytes peerTcp,
  SocketBytes peerUtp,
  SocketBytes dht,
  SocketBytes total,
  SocketBytes body,
});

BtTraffic? parseBtTraffic(Object? value) {
  if (value is! Map<String, dynamic>) return null;
  SocketBytes bytes(String name) {
    if (value[name] case {'received': int received, 'sent': int sent} when received >= 0 && sent >= 0) {
      return (received: received, sent: sent);
    }
    throw const FormatException('BT 流量计数无效');
  }

  return (
    trackerHttp: bytes('tracker_http'),
    trackerUdp: bytes('tracker_udp'),
    peerTcp: bytes('peer_tcp'),
    peerUtp: bytes('peer_utp'),
    dht: bytes('dht'),
    total: bytes('total'),
    body: bytes('body'),
  );
}
