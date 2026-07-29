import { Request, Response } from 'express';
import { StatusCodes } from 'http-status-codes';
import express from 'express';
import sendResponse from '../../../shared/sendResponse';
import { signalingService } from './signaling.service';

const router = express.Router();

router.get('/health', (_req: Request, res: Response) => {
  sendResponse(res, {
    success: true,
    statusCode: StatusCodes.OK,
    message: 'CallLink signaling healthy',
    data: {
      transport: 'socket.io',
      clients: signalingService.clients.size,
      rooms: signalingService.rooms.size,
    },
  });
});

export const SignalingRoutes = router;
