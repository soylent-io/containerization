/*
 * Copyright © 2026 Apple Inc. and the Containerization project authors.
 *
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *   https://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

#if defined(__linux__)

#include "cz_loop.h"

#include <errno.h>
#include <fcntl.h>
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

/* From <linux/loop.h>, which the static Linux SDK lacks. */
#define LOOP_SET_FD 0x4C00
#define LOOP_CLR_FD 0x4C01
#define LOOP_SET_STATUS64 0x4C04
#define LOOP_CONFIGURE 0x4C0A
#define LOOP_CTL_GET_FREE 0x4C82
#define LO_FLAGS_READ_ONLY 1
#define LO_FLAGS_AUTOCLEAR 4

struct loop_info64 {
    uint64_t lo_device;
    uint64_t lo_inode;
    uint64_t lo_rdevice;
    uint64_t lo_offset;
    uint64_t lo_sizelimit;
    uint32_t lo_number;
    uint32_t lo_encrypt_type;
    uint32_t lo_encrypt_key_size;
    uint32_t lo_flags;
    uint8_t lo_file_name[64];
    uint8_t lo_crypt_name[64];
    uint8_t lo_encrypt_key[32];
    uint64_t lo_init[2];
};

struct loop_config {
    uint32_t fd;
    uint32_t block_size;
    struct loop_info64 info;
    uint64_t reserved[8];
};

static int configure(int dev, int file, int readonly) {
    struct loop_config config;
    memset(&config, 0, sizeof(config));
    config.fd = (unsigned int)file;
    config.info.lo_flags = LO_FLAGS_AUTOCLEAR | (readonly ? LO_FLAGS_READ_ONLY : 0);
    if (ioctl(dev, LOOP_CONFIGURE, &config) == 0) {
        return 0;
    }
    if (errno != EINVAL && errno != ENOTTY) {
        return -errno;
    }
    // Kernels before 5.8 have no LOOP_CONFIGURE.
    if (ioctl(dev, LOOP_SET_FD, file) != 0) {
        return -errno;
    }
    struct loop_info64 info;
    memset(&info, 0, sizeof(info));
    info.lo_flags = LO_FLAGS_AUTOCLEAR | (readonly ? LO_FLAGS_READ_ONLY : 0);
    if (ioctl(dev, LOOP_SET_STATUS64, &info) != 0) {
        int err = -errno;
        ioctl(dev, LOOP_CLR_FD, 0);
        return err;
    }
    return 0;
}

int cz_loop_attach(const char *path, int readonly, char *out_dev, size_t out_dev_len) {
    int file = open(path, (readonly ? O_RDONLY : O_RDWR) | O_CLOEXEC);
    if (file < 0) {
        return -errno;
    }
    int control = open("/dev/loop-control", O_RDWR | O_CLOEXEC);
    if (control < 0) {
        int err = -errno;
        close(file);
        return err;
    }
    int result = -EBUSY;
    // Another attach can take the free device between GET_FREE and configure.
    for (int attempt = 0; attempt < 16 && result == -EBUSY; attempt++) {
        int number = ioctl(control, LOOP_CTL_GET_FREE);
        if (number < 0) {
            result = -errno;
            break;
        }
        snprintf(out_dev, out_dev_len, "/dev/loop%d", number);
        int dev = open(out_dev, (readonly ? O_RDONLY : O_RDWR) | O_CLOEXEC);
        if (dev < 0) {
            result = -errno;
            break;
        }
        result = configure(dev, file, readonly);
        if (result == 0) {
            result = dev;
        } else {
            close(dev);
        }
    }
    close(control);
    close(file);
    return result;
}

#endif /* __linux__ */
