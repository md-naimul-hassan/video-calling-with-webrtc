import dotenv from 'dotenv';
import path from 'path';

dotenv.config({ path: path.join(process.cwd(), '.env') });

export default {
  ip_address: process.env.IP || '0.0.0.0',
  port: Number(process.env.PORT) || 3000,
  node_env: process.env.NODE_ENV || 'development',
};
