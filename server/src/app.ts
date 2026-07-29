import express, { Request, Response } from 'express';
import cors from 'cors';
import { StatusCodes } from 'http-status-codes';
import globalErrorHandler from './app/middlewares/globalErrorHandler';
import router from './app/routes';
import { Morgan } from './shared/morgan';
import config from './config';

const app = express();

app.use((req, res, next) => {
  const start = process.hrtime();
  res.on('finish', () => {
    const diff = process.hrtime(start);
    const time = diff[0] * 1000 + diff[1] / 1e6;
    console.log(`${req.method} ${req.url} → ${time.toFixed(2)} ms`);
  });
  next();
});

app.use(Morgan.successHandler);
app.use(Morgan.errorHandler);

app.use(cors());
app.use(express.json());
app.use(express.urlencoded({ extended: true }));

app.use('/api/v1', router);

app.get('/', (_req: Request, res: Response) => {
  res.json({
    name: 'server is running',
    status: 'ok',
     health: '/api/v1/signaling/health',
  });
});

app.use(globalErrorHandler);

app.use((req: Request, res: Response) => {
  res.status(StatusCodes.NOT_FOUND).json({
    success: false,
    message: 'Not Found',
    errorMessages: [
      {
        path: req.originalUrl,
        message: "API DOESN'T EXIST",
      },
    ],
  });
});

export default app;
