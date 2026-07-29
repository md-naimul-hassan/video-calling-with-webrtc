import { randomUUID } from 'crypto';
import { Socket } from 'socket.io';
import { Client, OnlineUser, SignalMessage } from './signaling.client';

type PendingCall = {
  callId: string;
  roomId: string;
  caller: Client;
  callee: Client;
};

class SignalingService {
  rooms = new Map<string, Set<Client>>();
  clients = new Map<string, Client>();
  pendingCalls = new Map<string, PendingCall>();

  handleConnection(socket: Socket) {
    const peerId = socket.id;
    const client = new Client(peerId, socket);
    this.clients.set(peerId, client);

    client.send({ type: 'welcome', peerId });
    console.log(`[${peerId}] connected (${this.clients.size} online)`);

    socket.on('signal', (message: SignalMessage) => {
      try {
        if (!message || typeof message !== 'object') {
          client.send({ type: 'error', message: 'invalid message' });
          return;
        }
        this.handleMessage(client, message);
      } catch (error) {
        const err = error as Error;
        client.send({ type: 'error', message: err.message });
      }
    });

    socket.on('disconnect', () => this.removeClient(client));
    socket.on('error', () => this.removeClient(client));
  }

  handleMessage(client: Client, message: SignalMessage) {
    switch (message.type) {
      case 'join':
        this.joinRoom(client, message.roomId);
        break;
      case 'register':
        this.register(client, message.displayName);
        break;
      case 'call-user':
        this.callUser(client, message.to);
        break;
      case 'accept-call':
        this.acceptCall(client, message.callId);
        break;
      case 'reject-call':
        this.rejectCall(client, message.callId);
        break;
      case 'cancel-call':
        this.cancelCall(client, message.callId);
        break;
      case 'chat-message':
        this.sendChatMessage(client, message);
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
        client.send({ type: 'error', message: `unknown type: ${message.type}` });
    }
  }

  register(client: Client, rawDisplayName?: string) {
    const displayName = rawDisplayName?.trim().slice(0, 40);
    if (!displayName) {
      client.send({ type: 'error', message: 'displayName required' });
      return;
    }

    client.displayName = displayName;
    client.send({
      type: 'registered',
      peerId: client.id,
      displayName,
    });
    this.broadcastOnlineUsers();
  }

  callUser(caller: Client, calleeId?: string) {
    if (!caller.displayName) {
      caller.send({ type: 'error', message: 'register before calling' });
      return;
    }

    const callee = calleeId ? this.clients.get(calleeId) : undefined;
    if (!callee || !callee.displayName) {
      caller.send({ type: 'call-unavailable', message: 'User is offline' });
      return;
    }
    if (caller.id === callee.id) {
      caller.send({ type: 'call-unavailable', message: 'Cannot call yourself' });
      return;
    }
    if (caller.activeCallId || callee.activeCallId) {
      caller.send({ type: 'call-busy', message: 'User is busy' });
      return;
    }

    const callId = randomUUID();
    const roomId = randomUUID().replace(/-/g, '').slice(0, 12).toUpperCase();
    const call: PendingCall = { callId, roomId, caller, callee };
    this.pendingCalls.set(callId, call);
    caller.activeCallId = callId;
    callee.activeCallId = callId;

    caller.send({
      type: 'call-ringing',
      callId,
      roomId,
      to: callee.id,
      displayName: callee.displayName,
    });
    callee.send({
      type: 'incoming-call',
      callId,
      roomId,
      callerId: caller.id,
      callerName: caller.displayName,
    });
  }

  acceptCall(client: Client, callId?: string) {
    const call = callId ? this.pendingCalls.get(callId) : undefined;
    if (!call || call.callee.id !== client.id) {
      client.send({ type: 'call-unavailable', message: 'Call no longer available' });
      return;
    }

    call.caller.send({
      type: 'call-accepted',
      callId: call.callId,
      roomId: call.roomId,
      peerId: call.callee.id,
      displayName: call.callee.displayName ?? undefined,
    });
    call.callee.send({
      type: 'call-accepted',
      callId: call.callId,
      roomId: call.roomId,
      peerId: call.caller.id,
      displayName: call.caller.displayName ?? undefined,
    });
    this.finishPendingCall(call);
  }

  rejectCall(client: Client, callId?: string) {
    const call = callId ? this.pendingCalls.get(callId) : undefined;
    if (!call || call.callee.id !== client.id) return;

    call.caller.send({
      type: 'call-rejected',
      callId: call.callId,
      message: `${call.callee.displayName ?? 'User'} declined the call`,
    });
    this.finishPendingCall(call);
  }

  cancelCall(client: Client, callId?: string) {
    const call = callId ? this.pendingCalls.get(callId) : undefined;
    if (!call || call.caller.id !== client.id) return;

    call.callee.send({
      type: 'call-cancelled',
      callId: call.callId,
      message: 'Caller cancelled the call',
    });
    this.finishPendingCall(call);
  }

  sendChatMessage(sender: Client, message: SignalMessage) {
    const recipient = message.to ? this.clients.get(message.to) : undefined;
    const text = message.text?.trim().slice(0, 2000);
    if (!sender.displayName || !recipient?.displayName || !text) {
      sender.send({ type: 'error', message: 'Invalid chat message' });
      return;
    }

    const payload: SignalMessage = {
      type: 'chat-message',
      from: sender.id,
      to: recipient.id,
      displayName: sender.displayName,
      text,
      timestamp: new Date().toISOString(),
    };
    sender.send(payload);
    recipient.send(payload);
  }

  private finishPendingCall(call: PendingCall) {
    this.pendingCalls.delete(call.callId);
    call.caller.activeCallId = null;
    call.callee.activeCallId = null;
  }

  private broadcastOnlineUsers() {
    const users: OnlineUser[] = [...this.clients.values()]
      .filter((client) => client.displayName)
      .map((client) => ({
        peerId: client.id,
        displayName: client.displayName!,
      }));

    for (const client of this.clients.values()) {
      if (client.displayName) {
        client.send({ type: 'online-users', users });
      }
    }
  }

  joinRoom(client: Client, rawRoomId?: string) {
    const roomId = typeof rawRoomId === 'string' ? rawRoomId.toUpperCase() : '';
    if (!roomId) {
      client.send({ type: 'error', message: 'roomId required' });
      return;
    }

    if (client.roomId) {
      this.rooms.get(client.roomId)?.delete(client);
    }

    if (!this.rooms.has(roomId)) {
      this.rooms.set(roomId, new Set());
    }

    const room = this.rooms.get(roomId)!;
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

  relay(client: Client, message: SignalMessage) {
    const { to } = message;
    const target = to ? this.clients.get(to) : undefined;
    if (!to || !target) {
      client.send({ type: 'error', message: 'peer not found' });
      return;
    }

    target.send({ ...message, from: client.id });
  }

  leaveRoom(client: Client) {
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

  removeClient(client: Client) {
    if (!this.clients.has(client.id)) return;
    if (client.activeCallId) {
      const call = this.pendingCalls.get(client.activeCallId);
      if (call) {
        const other = call.caller.id === client.id ? call.callee : call.caller;
        other.send({
          type: 'call-cancelled',
          callId: call.callId,
          message: `${client.displayName ?? 'User'} disconnected`,
        });
        this.finishPendingCall(call);
      }
    }
    this.leaveRoom(client);
    this.clients.delete(client.id);
    this.broadcastOnlineUsers();
    console.log(`[${client.id}] disconnected (${this.clients.size} online)`);
  }
}

export const signalingService = new SignalingService();
