"""Private EC2 serving configuration; expose only through a secured proxy/tunnel."""
bind = '127.0.0.1:5000'
workers = 1
worker_class = 'sync'
threads = 1
timeout = 120
graceful_timeout = 30
preload_app = False
accesslog = '-'
errorlog = '-'
capture_output = True


def post_worker_init(worker):
    import numpy as np
    import torch
    from backend.app import _get_wav2vec, _predict_batch
    from backend.firebase_auth_guard import validate_configuration
    validate_configuration()
    torch.set_num_threads(2)
    worker.log.info('Checking speech checkpoint and text model before serving requests...')
    _get_wav2vec()
    scores = np.asarray(_predict_batch(['I feel okay today.']))
    if (scores.shape != (1, 10) or not np.isfinite(scores).all()
            or (scores < 0).any() or (scores > 1).any()
            or not np.isclose(scores.sum(), 1., atol=.01)):
        raise RuntimeError('Text model startup inference failed')
    worker.log.info('EmoTrack model startup checks passed; private server ready.')
