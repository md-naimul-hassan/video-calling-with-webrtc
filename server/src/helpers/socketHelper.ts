import colors from 'colors';
import { Server } from 'socket.io';
import { logger } from '../shared/logger';
import { signalingService } from '../app/modules/signaling/signaling.service';

const socket = (io: Server) => {
  io.on('connection', (clientSocket) => {
    logger.info(colors.blue(`Socket connected: ${clientSocket.id}`));
    signalingService.handleConnection(clientSocket);
  });
};

export const socketHelper = { socket };
