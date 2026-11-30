{pkgs, ...}: {
  environment.systemPackages = with pkgs; [
    # keep-sorted start
    blueutil
    colima
    docker-client
    finicky
    herdr-app
    iproute2mac
    utm
    # keep-sorted end
  ];
}
