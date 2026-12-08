import unittest
from unittest.mock import Mock, patch
import numpy as np
from backend import gunicorn_config as config
from backend import app as api


class ServerConfigTests(unittest.TestCase):
    def test_only_one_private_serial_worker(self):
        self.assertEqual(config.bind, '127.0.0.1:5000')
        self.assertEqual(config.workers, 1)
        self.assertEqual(config.threads, 1)
        self.assertEqual(config.worker_class, 'sync')
        self.assertFalse(config.preload_app)

    def test_startup_checks_both_models(self):
        worker = Mock()
        with patch.object(api, '_get_wav2vec') as voice, \
             patch.object(api, '_predict_batch', return_value=np.full((1, 10), .1)) as text, \
             patch('torch.set_num_threads'):
            config.post_worker_init(worker)
        voice.assert_called_once()
        text.assert_called_once()
        self.assertIn('startup checks passed', worker.log.info.call_args[0][0])

    def test_broken_text_model_prevents_readiness(self):
        worker = Mock()
        with patch.object(api, '_get_wav2vec'), \
             patch.object(api, '_predict_batch', return_value=np.full((1, 10), np.nan)), \
             patch('torch.set_num_threads'):
            with self.assertRaisesRegex(RuntimeError, 'Text model startup'):
                config.post_worker_init(worker)
        self.assertNotIn('startup checks passed', worker.log.info.call_args[0][0])


if __name__ == '__main__':
    unittest.main()
