class Client {
  constructor(id, socket) {
    this.id = id;
    this.socket = socket;
    this.roomId = null;
  }

  send(message) {
    this.socket.emit('signal', message);
  }
}

module.exports = { Client };
