FROM redhat/ubi9:latest
RUN dnf -y install \
    httpd \
    mod_auth_mellon \
    mod_ssl \
    && dnf clean all

RUN echo "LoadModule auth_mellon_module modules/mod_auth_mellon.so" \
    >> /etc/httpd/conf/httpd.conf

EXPOSE 443

CMD ["/usr/sbin/httpd", "-DFOREGROUND"]