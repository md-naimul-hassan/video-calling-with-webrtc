import { Server as HttpServer } from 'http';
import colors from 'colors';
import { Server } from 'socket.io';
import app from './app';
import config from './config';
import { socketHelper } from './helpers/socketHelper';
import { errorLogger, logger } from './shared/logger';

process.on('uncaughtException', (error) => {
  errorLogger.error('uncaughtException Detected', error);
  process.exit(1);
});

let server: HttpServer;

async function main() {
  try {
    const port = config.port;
    const host = config.ip_address || '0.0.0.0';

    server = app.listen(port, host, () => {
      logger.info(colors.yellow(`♻️  Application listening on ${host}:${port}`));
      logger.info(colors.cyan(`Socket.IO endpoint: http://${host}:${port}`));
    });

    const io = new Server(server, {
      pingTimeout: 60000,
      cors: {
        origin: '*',
        methods: ['GET', 'POST'],
      },
      transports: ['websocket', 'polling'],
    });

    socketHelper.socket(io);

    // eslint-disable-next-line @typescript-eslint/no-explicit-any
    (global as any).io = io;
  } catch (error) {
    errorLogger.error(colors.red('Failed to start CallLink server'), error);
    process.exit(1);
  }

  process.on('unhandledRejection', (error) => {
    if (server) {
      server.close(() => {
        errorLogger.error('UnhandledRejection Detected', error);
        process.exit(1);
      });
    } else {
      process.exit(1);
    }
  });
}

main();

process.on('SIGTERM', () => {
  logger.info('SIGTERM IS RECEIVE');
  if (server) {
    server.close();
  }
});
