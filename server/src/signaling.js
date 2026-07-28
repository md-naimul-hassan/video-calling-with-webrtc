const { Client } = require('./client');

class SignalingServer {
  constructor() {
    this.rooms = new Map();
    this.clients = new Map();
  }

  handleConnection(socket) {
    const peerId = socket.id;
    const client = new Client(peerId, socket);
    this.clients.set(peerId, client);

    client.send({ type: 'welcome', peerId });
    console.log(`[${peerId}] connected (${this.clients.size} online)`);

    socket.on('signal', (message) => {
      try {
        if (!message || typeof message !== 'object') {
          client.send({ type: 'error', message: 'invalid message' });
          return;
        }
        this.handleMessage(client, message);
      } catch (error) {
        client.send({ type: 'error', message: error.message });
      }
    });

    socket.on('disconnect', () => this.removeClient(client));
    socket.on('error', () => this.removeClient(client));
  }

  handleMessage(client, message) {
    const { type } = message;

    switch (type) {
      case 'join':
        this.joinRoom(client, message.roomId);
        break;
      case 'offer':
      case 'answer':
      case 'candidate':
        this.relay(client, message);
        break;
      case 'leave':
        this.leaveRoom(client);
        break;
      default:
        client.send({ type: 'error', message: `unknown type: ${type}` });
    }
  }

  joinRoom(client, rawRoomId) {
    const roomId = typeof rawRoomId === 'string' ? rawRoomId.toUpperCase() : '';
    if (!roomId) {
      client.send({ type: 'error', message: 'roomId required' });
      return;
    }

    if (client.roomId) {
      const previous = this.rooms.get(client.roomId);
      previous?.delete(client);
    }

    if (!this.rooms.has(roomId)) {
      this.rooms.set(roomId, new Set());
    }

    const room = this.rooms.get(roomId);
    if (room.size >= 2) {
      client.send({
        type: 'error',
        message: 'Room is full (max 2 participants)',
      });
      return;
    }

    client.roomId = roomId;
    room.add(client);

    const peers = [...room]
      .filter((peer) => peer.id !== client.id)
      .map((peer) => peer.id);

    client.send({ type: 'peers', roomId, peers });

    for (const peer of room) {
      if (peer.id === client.id) continue;
      peer.send({
        type: 'peer-joined',
        peerId: client.id,
        roomId,
      });
    }

    console.log(`[${client.id}] joined room ${roomId} (${room.size} in room)`);
  }

  relay(client, message) {
    const { to } = message;
    const target = this.clients.get(to);
    if (!to || !target) {
      client.send({ type: 'error', message: 'peer not found' });
      return;
    }

    target.send({ ...message, from: client.id });
  }

  leaveRoom(client) {
    const { roomId } = client;
    if (!roomId) return;

    const room = this.rooms.get(roomId);
    room?.delete(client);

    for (const peer of room ?? []) {
      peer.send({
        type: 'peer-left',
        peerId: client.id,
        roomId,
      });
    }

    if (room && room.size === 0) {
      this.rooms.delete(roomId);
    }

    console.log(`[${client.id}] left room ${roomId}`);
    client.roomId = null;
  }

  removeClient(client) {
    if (!this.clients.has(client.id)) return;
    this.leaveRoom(client);
    this.clients.delete(client.id);
    console.log(`[${client.id}] disconnected (${this.clients.size} online)`);
  }
}

module.exports = { SignalingServer };
