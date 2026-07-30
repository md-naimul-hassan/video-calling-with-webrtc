// const http = require('http');
// const express = require('express');
// const { Server } = require('socket.io');
// const { SignalingServer } = require('./signaling');

// const PORT = 3000;

// const app = express();
// const signaling = new SignalingServer();

// app.get('/', (_req, res) => {
//   res.json({
//     name: 'CallLink signaling server',
//     status: 'ok',
//     transport: 'socket.io',
//     url: `http://localhost:${PORT}`,
//   });
// });

// app.get('/health', (_req, res) => {
//   res.json({
//     status: 'ok',
//     clients: signaling.clients.size,
//     rooms: signaling.rooms.size,
//   });
// });

// const server = http.createServer(app);
// const io = new Server(server, {
//   cors: {
//     origin: '*',
//     methods: ['GET', 'POST'],
//   },
//   transports: ['websocket', 'polling'],
// });

// io.on('connection', (socket) => {
//   signaling.handleConnection(socket);
// });

// server.listen(PORT, '0.0.0.0', () => {
//   console.log(`CallLink signaling server listening on http://0.0.0.0:${PORT}`);
//   console.log(`Socket.IO endpoint: http://0.0.0.0:${PORT}`);
// });
