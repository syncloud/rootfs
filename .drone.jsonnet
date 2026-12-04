local name = "rootfs";

local debootstrap_build(distro, arch, dind) = [{
    kind: "pipeline",
    name: distro + "-" + arch,

    platform: {
        os: "linux",
        arch: arch
    },
    trigger: {
        event: {
            exclude: [ "pull_request" ]
        }
    },
    steps: [
        {
            name: "bootstrap",
            image: "debian:" + distro + "-slim",
            commands: [
                "./bootstrap/bootstrap-" + distro + ".sh " + arch
            ],
            privileged: true
        },
        {
            name: "build",
            image: "docker:" + dind,
            commands: [
                "./build.sh " + distro + " " + arch
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "test",
            image: "docker:" + dind,
            commands: [
                "./test.sh " + distro + " " + arch
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "cleanup",
            image: "debian:bookworm-slim",
            commands: [
                "./cleanup.sh"
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ],
            when: {
              status: [ "failure", "success" ]
            }
        },
        {
            name: "publish to github",
            image: "plugins/github-release:1.0.0",
            settings: {
                api_key: {
                    from_secret: "github_token"
                },
                files: "rootfs-*.tar.gz",
                overwrite: true,
                file_exists: "overwrite"
            },
            when: {
                event: [ "tag" ]
            }
        },
        {
            name: "docker bootstrap",
            image: "docker:" + dind,
            environment: {
                DOCKER_USERNAME: {
                    from_secret: "DOCKER_USERNAME"
                },
                DOCKER_PASSWORD: {
                    from_secret: "DOCKER_PASSWORD"
                }
            },
            when: {
                event: [ "tag" ]
            },
            commands: [
                "./docker/push-bootstrap.sh " + distro + " " + arch
            ],
            volumes: [
               {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "docker platform",
            image: "docker:" + dind,
            environment: {
                DOCKER_USERNAME: {
                    from_secret: "DOCKER_USERNAME"
                },
                DOCKER_PASSWORD: {
                    from_secret: "DOCKER_PASSWORD"
                }
            },
            when: {
                event: [ "tag" ]
            },
            commands: [
                "./docker/push-platform.sh " + distro + " " + arch
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "artifact",
            image: "appleboy/drone-scp:1.6.4",
            settings: {
                host: {
                    from_secret: "artifact_host"
                },
                username: "artifact",
                key: {
                    from_secret: "artifact_key"
                },
                timeout: "2m",
                command_timeout: "2m",
                target: "/home/artifact/repo/" + name + "/${DRONE_BUILD_NUMBER}-" + distro + "-" + arch,
                source: [
                    "integration/log/*",
                    "log/*",
                    "rootfs-" + distro + "-" + arch + ".tar.gz"
                ]
            },
            when: {
              status: [ "failure", "success" ]
            }
        }
    ],
    services: [
            {
                name: "docker",
                image: "docker:" + dind,
                privileged: true,
                volumes: [
                    {
                        name: "dockersock",
                        path: "/var/run"
                    }
                ]
            }
    ],
    volumes: [
         {
                name: "dockersock",
                temp: {}
            }
    ]
}];

// Buster pipeline: no debootstrap, no GitHub release, no bootstrap image.
// Refreshes a pinned platform-buster base image by re-running snap install,
// then republishes as a Docker test image only.
local buster_build(arch, dind) = [{
    kind: "pipeline",
    name: "buster-" + arch,

    platform: {
        os: "linux",
        arch: arch
    },
    trigger: {
        event: {
            exclude: [ "pull_request" ]
        }
    },
    steps: [
        {
            name: "build",
            image: "docker:" + dind,
            commands: [
                "./build-buster.sh " + arch
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "cleanup",
            image: "debian:bookworm-slim",
            commands: [
                "./cleanup.sh"
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ],
            when: {
              status: [ "failure", "success" ]
            }
        },
        {
            name: "docker platform",
            image: "docker:" + dind,
            environment: {
                DOCKER_USERNAME: {
                    from_secret: "DOCKER_USERNAME"
                },
                DOCKER_PASSWORD: {
                    from_secret: "DOCKER_PASSWORD"
                }
            },
            when: {
                event: [ "tag" ]
            },
            commands: [
                "./docker/push-platform.sh buster " + arch
            ],
            volumes: [
                {
                    name: "dockersock",
                    path: "/var/run"
                }
            ]
        },
        {
            name: "artifact",
            image: "appleboy/drone-scp:1.6.4",
            settings: {
                host: {
                    from_secret: "artifact_host"
                },
                username: "artifact",
                key: {
                    from_secret: "artifact_key"
                },
                timeout: "2m",
                command_timeout: "2m",
                target: "/home/artifact/repo/" + name + "/${DRONE_BUILD_NUMBER}-buster-" + arch,
                source: [
                    "integration/log/*",
                    "log/*"
                ]
            },
            when: {
              status: [ "failure", "success" ]
            }
        }
    ],
    services: [
            {
                name: "docker",
                image: "docker:" + dind,
                privileged: true,
                volumes: [
                    {
                        name: "dockersock",
                        path: "/var/run"
                    }
                ]
            }
    ],
    volumes: [
         {
                name: "dockersock",
                temp: {}
            }
    ]
}];

local manifest(image, distro) = {
    kind: "pipeline",
    name: image + "-" + distro + " manifest",
    depends_on: [ distro + "-amd64", distro + "-arm64", distro + "-arm" ],
    trigger: {
        event: [ "tag" ]
    },
    steps: [
        {
            name: "manifest",
            image: "plugins/manifest:1.4",
            settings: {
                username: {
                    from_secret: "DOCKER_USERNAME"
                },
                password: {
                    from_secret: "DOCKER_PASSWORD"
                },
                target: "syncloud/" + image + "-" + distro + ":${DRONE_TAG}",
                template: "syncloud/" + image + "-" + distro + ":${DRONE_TAG}-ARCH",
                platforms: [ "linux/amd64", "linux/arm64", "linux/arm" ]
            }
        }
    ]
};

buster_build("amd64", "20.10.21-dind") +
buster_build("arm64", "20.10.21-dind") +
buster_build("arm", "24.0.9-dind") +
debootstrap_build("bookworm", "amd64", "20.10.21-dind") +
debootstrap_build("bookworm", "arm64", "20.10.21-dind") +
debootstrap_build("bookworm", "arm", "24.0.9-dind") +
debootstrap_build("trixie", "amd64", "20.10.21-dind") +
debootstrap_build("trixie", "arm64", "20.10.21-dind") +
debootstrap_build("trixie", "arm", "24.0.9-dind") +
[
    manifest("platform", "buster"),
    manifest("platform", "bookworm"),
    manifest("platform", "trixie"),
    manifest("bootstrap", "bookworm"),
    manifest("bootstrap", "trixie")
]
