import express from 'express';
import { SignalingRoutes } from '../modules/signaling/signaling.routes';

const router = express.Router();

const apiRoutes = [
  { path: '/signaling', route: SignalingRoutes },
];

apiRoutes.forEach((route) => router.use(route.path, route.route));

export default router;
