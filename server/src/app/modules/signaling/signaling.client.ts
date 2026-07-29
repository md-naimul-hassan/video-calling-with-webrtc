import { Socket } from 'socket.io';

export type SignalMessage = {
  type: string;
  roomId?: string;
  to?: string;
  from?: string;
  peerId?: string;
  peers?: string[];
  callId?: string;
  callerId?: string;
  callerName?: string;
  displayName?: string;
  users?: OnlineUser[];
  text?: string;
  timestamp?: string;
  sdp?: unknown;
  candidate?: unknown;
  message?: string;
};

export type OnlineUser = {
  peerId: string;
  displayName: string;
};

export class Client {
  id: string;
  socket: Socket;
  roomId: string | null = null;
  displayName: string | null = null;
  activeCallId: string | null = null;

  constructor(id: string, socket: Socket) {
    this.id = id;
    this.socket = socket;
  }

  send(message: SignalMessage) {
    this.socket.emit('signal', message);
  }
}
