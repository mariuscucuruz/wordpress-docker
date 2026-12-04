# [init stage] Prerequisites & dependencies
FROM wordpress:7.1-php8.5-fpm as base_wp

RUN apt-get update \
  && apt-get install -yyq --no-install-recommends \
     pkg-config build-essential imagemagick perl \
     openssl libssl-dev libmemcached-dev zlib1g-dev sqlite3 \
  && apt-get clean \
  && rm -rf /var/lib/apt/lists/*

RUN cp /usr/local/etc/php/php.ini-production /usr/local/etc/php/php.ini

COPY docker/php/custom.ini /usr/local/etc/php/conf.d/docker-php.ini

RUN pecl install memcached-3.2.0 \
  && docker-php-ext-enable memcached \
  && docker-php-ext-configure pcntl --enable-pcntl && docker-php-ext-install -j"$(nproc)" pcntl \
  && docker-php-ext-install -j"$(nproc)" bcmath sockets opcache exif zip intl \
  && docker-php-ext-configure gd --with-freetype --with-jpeg && docker-php-ext-install -j"$(nproc)" gd


# [optional stage] Install & configure new WordPress instance 
# if you need to perform aditional setup tasks at build time, such
# as installing plugins or themes, or running WP CLI commands.
# This stage is not required for a basic WordPress installation.
FROM wordpress:7.1-php8.5-fpm as wordpressbuild

RUN cp /usr/local/etc/php/php.ini-development /usr/local/etc/php/php.ini
COPY --from=wordpress:cli-php8.5 /usr/local/bin/wp /usr/local/bin/wp

WORKDIR /var/www/html

# add custom files to the image
COPY ./.env     /var/www/html/.env
COPY wp/plugins /var/www/html/wp-content/plugins
COPY wp/themes  /var/www/html/wp-content/themes
COPY wp/uploads /var/www/html/wp-content/uploads

RUN  mkdir -m 777 -p /var/www/html/wp-content/uploads \
  && find /var/www/html -type f -exec chmod 664 {} + \
  && find /var/www/html -type d -exec chmod 755 {} + 

RUN  wp --allow-root core download --quiet \
  && wp --allow-root config create --force --skip-check \
        --dbname=${WORDPRESS_DB_NAME:-wordpress} \
        --dbuser=${WORDPRESS_DB_USERNAME:-wpdbuser} \
        --dbpass=${WORDPRESS_DB_PASSWORD:-wpdbpassword} \
        --dbhost=${WORDPRESS_DB_HOST:-database} \
        --dbprefix=${WORDPRESS_TABLE_PREFIX:-wp_} \
        --locale=en_GB \
  && wp --allow-root core install --quiet\
        --url="${APP_HOST:-damimporter.localhost}" \
        --title="${APP_NAME:-WordPress}" \
        --admin_user="${WORDPRESS_USERNAME:-admin}" \
        --admin_password="${WORDPRESS_PASSWORD:-password}" \
        --admin_email="${WORDPRESS_EMAIL:-admin@example.com}" \
  && wp --allow-root cli cache clear \
  && wp --allow-root cli update \
  && wp --allow-root cli cache prune

RUN  wp core update --allow-root \
  && wp core update-db --allow-root \
  && wp core check-update --allow-root

RUN wp language core update --allow-root \
   && wp plugin --all upgrade --allow-root \
   && wp theme --all upgrade --allow-root \
   && wp cache flush --allow-root


# [final stage] Install & configure new WordPress instance 
FROM base_wp

COPY --from=wordpress:cli-php8.5 /usr/local/bin/wp /usr/local/bin/wp
COPY --from=composer /usr/bin/composer /usr/bin/composer
ENV COMPOSER_ALLOW_SUPERUSER 1

# change the UID / GID of www-data to match host user
ARG UID=${UID:-1000}
ARG GID=${GID:-1000}

RUN groupmod -o -g ${GID} www-data && usermod -o -u ${UID} -g ${GID} www-data

WORKDIR /var/www/html

# add custom files to the image
COPY wp/plugins /var/www/html/wp-content/plugins
COPY wp/themes  /var/www/html/wp-content/themes
COPY wp/uploads /var/www/html/wp-content/uploads
# COPY --from=wordpressbuild /var/www/html /var/www/html

RUN wp cli cache clear --allow-root && \
    wp cli update --allow-root && \
    wp cli cache prune --allow-root

RUN echo "Front-End Ready!"

# WP instance is not available at build time
#RUN wp allow-root core update && \
#    wp allow-root core update-db && \
#    wp allow-root core check-update && \
#    wp allow-root language core update && \
#    wp allow-root plugin --all upgrade && \
#    wp allow-root theme --all upgrade && \
#    wp allow-root cache flush --allow-root
